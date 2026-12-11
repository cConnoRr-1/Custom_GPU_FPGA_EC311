`timescale 1ns/1ps
module rasterizer #(
    parameter RENDER_SCALE = 0
)(
    input wire clk, reset, valid,
    output wire ready,
    input wire [111:0] v0, v1, v2,
    output wire fragment,
    output reg [14+2*RENDER_SCALE:0] address,
    output reg [15:0] color,
    output wire [15:0] depth,
    input wire ordered_strip, fragment_ready
);
    localparam IDLE=0, AREA_DELTAS=1, AREA_MUL=2, AREA_DIFF=3, PREP=4,
               EDGE_DELTAS=5, EDGE_MUL=6, SETUP=7,
               WEIGHT_READ=8, WEIGHT_MUL=9, WEIGHT_SUM=10, NUM=11,
               START=12, WAIT_DIV=13, PIXEL=14, GAP=15;
    localparam ADDRESS_BITS = 15 + 2*RENDER_SCALE;
    localparam signed [11:0] SCREEN_X_MAX = (160 << RENDER_SCALE) - 1;
    localparam signed [11:0] SCREEN_Y_MAX = (120 << RENDER_SCALE) - 1;
    localparam [ADDRESS_BITS-1:0] ROW_STRIDE = 160 << RENDER_SCALE;
    localparam COORD_FRACTION_BITS = 16 - RENDER_SCALE;
    // Bound actual raster coordinates before the signed 12-bit subtraction.
    localparam signed [31:0] GUARD_Q = 32'sd67108864 >>> RENDER_SCALE;

    reg [3:0] state;
    reg [1:0] term, gap_remaining;
    reg signed [11:0] vx [0:2];
    reg signed [11:0] vy [0:2];
    reg signed [16:0] q [0:2];
    reg signed [11:0] x, y, x0, y0, x1, y1;
    reg [ADDRESS_BITS-1:0] row_address;
    reg [23:0] area;
    reg signed [11:0] step_x [0:2];
    reg signed [11:0] step_y [0:2];
    reg [2:0] inclusive;
    reg signed [23:0] edge_row [0:2];
    reg signed [23:0] edge_pixel [0:2];
    reg signed [55:0] numerator, z_row, z_pixel, dz_x, dz_y;
    wire signed [55:0] quotient;
    wire division_done;
    setup_divider divider(clk, reset, state == START, numerator, area,
                          /* busy */ , division_done, quotient);

    wire signed [31:0] x_in [0:2];
    wire signed [31:0] y_in [0:2];
    wire signed [31:0] z_in [0:2];
    assign x_in[0] = v0[31:0]; assign y_in[0] = v0[63:32]; assign z_in[0] = v0[95:64];
    assign x_in[1] = v1[31:0]; assign y_in[1] = v1[63:32]; assign z_in[1] = v1[95:64];
    assign x_in[2] = v2[31:0]; assign y_in[2] = v2[63:32]; assign z_in[2] = v2[95:64];

    function in_range;
        input signed [31:0] coordinate;
        begin
            in_range = coordinate >= -GUARD_Q && coordinate < GUARD_Q;
        end
    endfunction

    function [16:0] clamp_q;
        input signed [31:0] value;
        begin
            clamp_q = value > 65535 ? 17'd65535 : {1'b0, value[15:0]};
        end
    endfunction

    reg signed [11:0] min_x01, max_x01, min_y01, max_y01;
    reg signed [11:0] min_x, max_x, min_y, max_y;
    reg signed [23:0] cross;
    wire signed [11:0] edge_dx [0:3], edge_dy [0:3];
    wire signed [23:0] edge_difference [0:3];

    // The fourth equation computes the signed area before winding is
    // normalized. The other three are evaluated at the clipped origin.
    genvar k;
    generate for (k=0; k<4; k=k+1) begin : edge_setup
        localparam IS_AREA=(k==3);
        localparam A=IS_AREA ? 0 : (k+1)%3;
        localparam B=IS_AREA ? 1 : (k+2)%3;
        wire signed [11:0] px = IS_AREA ? vx[2] : x0;
        wire signed [11:0] py = IS_AREA ? vy[2] : y0;
        reg signed [11:0] dx, dy, ox, oy;
        reg signed [23:0] left_product, right_product;
        assign edge_dx[k] = dx;
        assign edge_dy[k] = dy;
        assign edge_difference[k] = left_product - right_product;

        always @(posedge clk) begin
            if (state == (IS_AREA ? AREA_DELTAS : EDGE_DELTAS)) begin
                dx <= vx[B] - vx[A];
                dy <= vy[B] - vy[A];
                ox <= px - vx[A];
                oy <= py - vy[A];
            end
            if (state == (IS_AREA ? AREA_MUL : EDGE_MUL)) begin
                left_product <= dx * oy;
                right_product <= dy * ox;
            end
        end
    end endgenerate

    wire [ADDRESS_BITS-1:0] first_row = y0[11:0];
    wire [ADDRESS_BITS-1:0] first_col = x0[11:0];
    wire [ADDRESS_BITS-1:0] first_row_address =
        (first_row << (7+RENDER_SCALE)) + (first_row << (5+RENDER_SCALE));
    wire [2:0] inside_edge;
    genvar g;
    generate for (g=0; g<3; g=g+1) begin : coverage
        assign inside_edge[g] = edge_pixel[g] > 0 ||
                                (edge_pixel[g] == 0 && inclusive[g]);
    end endgenerate
    assign ready = state == IDLE;
    assign fragment = state == PIXEL && (&inside_edge);
    wire advance_pixel = state == PIXEL && (!ordered_strip || !fragment || fragment_ready);
    assign depth = z_pixel <= 0 ? 16'd1 :
                   z_pixel >= 56'sd268431360 ? 16'hffff :
                   z_pixel[27:12] == 0 ? 16'd1 : z_pixel[27:12];

    // Multiply selected weights in parallel, then sum in two stages.
    wire signed [40:0] weighted_product [0:2];
    reg signed [43:0] weighted_pair, weighted_last;
    wire signed [43:0] weighted = weighted_pair + weighted_last;

    integer i;
    genvar j;
    generate for (j=0; j<3; j=j+1) begin : equations
        wire signed [11:0] dx = edge_dx[j];
        wire signed [11:0] dy = edge_dy[j];
        wire signed [23:0] sx = step_x[j];
        wire signed [23:0] sy = step_y[j];
        reg signed [23:0] weight;
        reg signed [40:0] product;
        assign weighted_product[j] = product;
        always @(posedge clk) begin
            if (state == WEIGHT_READ)
                weight <= term == 0 ? edge_row[j] : term == 1 ? sx : sy;
            if (state == WEIGHT_MUL)
                product <= weight * q[j];
            if (state == SETUP) begin
                step_x[j] <= -dy;
                step_y[j] <= dx;
                inclusive[j] <= dy < 0 || (dy == 0 && dx > 0);
                edge_row[j] <= edge_difference[j];
                edge_pixel[j] <= edge_difference[j];
            end else if (advance_pixel) begin
                if (x == x1) begin
                    edge_row[j] <= edge_row[j] + step_y[j];
                    edge_pixel[j] <= edge_row[j] + step_y[j];
                end else
                    edge_pixel[j] <= edge_pixel[j] + step_x[j];
            end
        end
    end endgenerate

    // For the two triangles of a Doom strip, the right and bottom edges
    // of the bounding box are exclusive. The edge tests still own coverage.
    wire signed [11:0] right_bound = max_x - (ordered_strip ? 12'sd1 : 12'sd0);
    wire signed [11:0] bottom_bound = max_y - (ordered_strip ? 12'sd1 : 12'sd0);

    always @(posedge clk) begin
        if (reset)
            state <= IDLE;
        else case (state)
            IDLE: if (valid &&
                      in_range(x_in[0]) && in_range(x_in[1]) && in_range(x_in[2]) &&
                      in_range(y_in[0]) && in_range(y_in[1]) && in_range(y_in[2]) &&
                      z_in[0] > 0 && z_in[1] > 0 && z_in[2] > 0) begin
                for (i=0; i<3; i=i+1) begin
                    vx[i] <= x_in[i][COORD_FRACTION_BITS +: 12];
                    vy[i] <= y_in[i][COORD_FRACTION_BITS +: 12];
                    q[i] <= clamp_q(z_in[i]);
                end
                color <= v0[111:96];
                state <= AREA_DELTAS;
            end
            AREA_DELTAS: begin
                // Compute bounds alongside area, with one comparison stage per clock.
                min_x01 <= vx[0] < vx[1] ? vx[0] : vx[1];
                max_x01 <= vx[0] > vx[1] ? vx[0] : vx[1];
                min_y01 <= vy[0] < vy[1] ? vy[0] : vy[1];
                max_y01 <= vy[0] > vy[1] ? vy[0] : vy[1];
                state <= AREA_MUL;
            end
            AREA_MUL: begin
                min_x <= min_x01 < vx[2] ? min_x01 : vx[2];
                max_x <= max_x01 > vx[2] ? max_x01 : vx[2];
                min_y <= min_y01 < vy[2] ? min_y01 : vy[2];
                max_y <= max_y01 > vy[2] ? max_y01 : vy[2];
                state <= AREA_DIFF;
            end
            AREA_DIFF: begin
                cross <= edge_difference[3];
                x0 <= min_x < 0 ? 12'sd0 : min_x;
                x1 <= right_bound > SCREEN_X_MAX ? SCREEN_X_MAX : right_bound;
                y0 <= min_y < 0 ? 12'sd0 : min_y;
                y1 <= bottom_bound > SCREEN_Y_MAX ? SCREEN_Y_MAX : bottom_bound;
                state <= PREP;
            end
            PREP: begin
                // Winding normalization uses only the registered area sign.
                // Viewport rejection controls advancement to edge setup.
                if (cross < 0) begin
                    vx[1] <= vx[2]; vy[1] <= vy[2]; q[1] <= q[2];
                    vx[2] <= vx[1]; vy[2] <= vy[1]; q[2] <= q[1];
                end
                area <= cross < 0 ? -cross : cross;
                state <= (cross == 0 || x0 > x1 || y0 > y1) ? IDLE : EDGE_DELTAS;
            end
            EDGE_DELTAS: state <= EDGE_MUL;
            EDGE_MUL: state <= SETUP;
            SETUP: begin
                x <= x0; y <= y0;
                row_address <= first_row_address;
                address <= first_row_address + first_col;
                term <= 0;
                // Ordered Doom strips use texture data and do not require a depth plane.
                state <= ordered_strip ? PIXEL : WEIGHT_READ;
            end
            WEIGHT_READ: state <= WEIGHT_MUL;
            WEIGHT_MUL: state <= WEIGHT_SUM;
            WEIGHT_SUM: begin
                weighted_pair <= weighted_product[0] + weighted_product[1];
                weighted_last <= weighted_product[2];
                state <= NUM;
            end
            NUM: begin
                numerator <= $signed(weighted) <<< 12;
                state <= START;
            end
            START: state <= WAIT_DIV;
            WAIT_DIV: if (division_done) begin
                case (term)
                    0: begin z_pixel <= quotient; z_row <= quotient; end
                    1: dz_x <= quotient;
                    default: dz_y <= quotient;
                endcase
                term <= term + 1'b1;
                state <= term == 2 ? PIXEL : WEIGHT_READ;
            end
            PIXEL: if (advance_pixel) begin
                state <= ordered_strip ? PIXEL : GAP;
                gap_remaining <= RENDER_SCALE == 0 ? 2'd0 : 2'd2;
                if (x == x1) begin
                    if (y == y1)
                        state <= IDLE;
                    x <= x0; y <= y + 1'b1;
                    row_address <= row_address + ROW_STRIDE;
                    address <= row_address + ROW_STRIDE + first_col;
                    z_row <= z_row + dz_y;
                    z_pixel <= z_row + dz_y;
                end else begin
                    x <= x + 1'b1;
                    address <= address + 1'b1;
                    z_pixel <= z_pixel + dz_x;
                end
            end
            GAP: begin
                if (RENDER_SCALE == 0 || gap_remaining == 0)
                    state <= PIXEL;
                else
                    gap_remaining <= gap_remaining - 1'b1;
            end
            default: state <= IDLE;
        endcase
    end
endmodule
