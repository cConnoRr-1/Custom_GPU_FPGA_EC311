`timescale 1ns/1ps
// Ordered, palette-indexed column and span commands for the shared back buffer.
module doom_draw #(
    parameter RENDER_SCALE = 0,
    parameter USE_TRIANGLES = 0
)(
    input wire clk, reset, enabled, front_bank,
    input wire [7:0] serial_byte,
    input wire serial_valid, serial_error,
    output reg failed,
    output wire present,
    input wire presented,
    output wire pixel_write,
    output reg [14+2*RENDER_SCALE:0] pixel_address,
    output wire [7:0] pixel_index,
    input wire [7:0] scan_index,
    output reg [15:0] scan_rgb,
    output wire triangle_valid,
    input wire triangle_ready,
    output wire [111:0] triangle_v0, triangle_v1, triangle_v2,
    input wire fragment_valid,
    output wire fragment_ready,
    input wire [14+2*RENDER_SCALE:0] fragment_address
);
    localparam WIDTH = 160 << RENDER_SCALE;
    localparam ADDRESS_BITS = 15 + 2*RENDER_SCALE;
    localparam OPCODE=0, HEADER=1, DECODE=2, UPLOAD=3, PALETTE=4, LITERAL=5,
               SAMPLE=6, SHADE=7, DRAW=8, SWAP=9, CHECK=10,
               TEXEL=11, LIT=12, RANGE=13, COORD=14, TRI_START=15, TRI_WAIT=16;
    reg [4:0] state;
    reg [7:0] opcode;
    reg [3:0] header_index, last_header;
    reg [15:0] upload_address;
    reg [23:0] destination;
    reg [15:0] remaining, texture_base;
    reg [7:0] light_page;
    reg [31:0] position, step;
    reg [ADDRESS_BITS-1:0] stride;
    reg [24:0] last_pixel;
    reg [16:0] distance;
    reg [8:0] palette_byte;
    reg [7:0] palette_low;

    reg [ADDRESS_BITS-1:0] coord_bits;
    reg [4:0] coord_left;
    reg [9:0] coord_row, coord_remainder;
    wire [10:0] coord_trial = {coord_remainder, coord_bits[ADDRESS_BITS-1]};
    wire coord_fits = coord_trial >= WIDTH;
    wire [9:0] next_remainder = coord_fits ? coord_trial - WIDTH : coord_trial;
    wire [9:0] next_row = {coord_row[8:0], coord_fits};
    reg [9:0] left, top, right, bottom;
    reg second_triangle;

    function [111:0] screen_vertex;
        input [9:0] x, y;
        reg [31:0] qx, qy;
        begin
            qx = {22'd0, x} << (16-RENDER_SCALE);
            qy = {22'd0, y} << (16-RENDER_SCALE);
            screen_vertex = {16'd0, 32'd1, qy, qx};
        end
    endfunction

    // Textured strips are rectangles split along their top-left to bottom-right
    // diagonal. Submit the upper-right triangle first. With integer sample
    // positions and top-left coverage, surviving pixels follow the old order.
    assign triangle_v0 = USE_TRIANGLES ? screen_vertex(left, top) : 112'd0;
    assign triangle_v1 = !USE_TRIANGLES ? 112'd0 :
                         screen_vertex(right, second_triangle ? bottom : top);
    assign triangle_v2 = !USE_TRIANGLES ? 112'd0 :
                         screen_vertex(second_triangle ? left : right, bottom);
    assign triangle_valid = USE_TRIANGLES && enabled && !failed && state == TRI_START;
    assign fragment_ready = USE_TRIANGLES && enabled && !failed &&
                            state == TRI_WAIT && remaining != 0;

    // The GPU can receive one byte roughly every 167 clocks at 6 Mbaud. The queue
    // covers the few bytes arriving while a long draw command is executing.
    reg [7:0] fifo [0:31];
    reg [4:0] head, tail;
    wire [4:0] next_tail = tail + 1'b1;
    wire [7:0] data = fifo[head];
    wire can_pop = state == OPCODE || state == HEADER || state == UPLOAD ||
                   state == PALETTE || state == LITERAL;
    wire pop = enabled && !failed && can_pop && head != tail;
    wire full = next_tail == head;
    always @(posedge clk) begin
        if (reset || !enabled) begin
            head <= 0;
            tail <= 0;
        end else begin
            if (serial_valid && !full) begin
                fifo[tail] <= serial_byte;
                tail <= next_tail;
            end
            if (pop)
                head <= head + 1'b1;
        end
    end

    // Columns use up to 128 bytes and floors use a 64x64 tile. The top 8 KiB
    // stores 32 resident lighting tables. Both reads are synchronous.
    wire [7:0] texel_data;
    reg [7:0] sampled;
    wire [15:0] offset = opcode == 8'h03 ? {9'd0, position[22:16]} :
                         {4'd0, position[15:10], position[31:26]};
    wire [15:0] read_address = state == SHADE ? {light_page, sampled} : texture_base + offset;
    doom_texture_ram texture_ram(
        .clk(clk), .reading(state == SAMPLE || state == SHADE), .read_address(read_address),
        .read_data(texel_data), .writing(state == UPLOAD && pop), .write_address(upload_address),
        .write_data(data));
    always @(posedge clk)
        if (state == TEXEL || state == LIT)
            sampled <= texel_data;

    // The palette travels with its framebuffer bank and switches at vblank.
    // VGA allows four core clocks per displayed pixel, including this read.
    (* ram_style = "block" *) reg [15:0] palettes [0:511];
    always @(posedge clk) begin
        scan_rgb <= palettes[{front_bank, scan_index}];
        if (state == PALETTE && pop && palette_byte[0])
            palettes[{!front_bank, palette_byte[8:1]}] <= {data, palette_low};
    end

    assign present = enabled && !failed && state == SWAP;
    assign pixel_write = enabled && !failed && (state == DRAW || (state == LITERAL && pop));
    assign pixel_index = state == DRAW ? sampled : data;

    always @(posedge clk) begin
        if (reset || !enabled) begin
            state <= OPCODE;
            failed <= 0;
        end else if (serial_error || (serial_valid && full)) begin
            failed <= 1;
        end else if (!failed) case (state)
            OPCODE: if (pop) begin
                opcode <= data;
                header_index <= 0;
                case (data)
                    8'h01: begin last_header <= 3; state <= HEADER; end
                    8'h02: begin palette_byte <= 0; state <= PALETTE; end
                    8'h03, 8'h04: begin last_header <= 15; state <= HEADER; end
                    8'h05: begin last_header <= 4; state <= HEADER; end
                    8'h06: state <= SWAP;
                    default: failed <= 1;
                endcase
            end
            HEADER: if (pop) begin
                if (opcode == 8'h01) case (header_index)
                    0: upload_address[7:0] <= data;
                    1: upload_address[15:8] <= data;
                    2: remaining[7:0] <= data;
                    3: remaining[15:8] <= data;
                    default: ;
                endcase
                else case (header_index)
                    0: destination[7:0] <= data;
                    1: destination[15:8] <= data;
                    2: destination[23:16] <= data;
                    3: remaining[7:0] <= data;
                    4: remaining[15:8] <= data;
                    5: texture_base[7:0] <= data;
                    6: texture_base[15:8] <= data;
                    7: light_page <= data;
                    8: position[7:0] <= data;
                    9: position[15:8] <= data;
                    10: position[23:16] <= data;
                    11: position[31:24] <= data;
                    12: step[7:0] <= data;
                    13: step[15:8] <= data;
                    14: step[23:16] <= data;
                    15: step[31:24] <= data;
                endcase
                header_index <= header_index + 1'b1;
                if (header_index == last_header)
                    state <= DECODE;
            end
            DECODE: begin
                if (remaining == 0) failed <= 1;
                if (opcode == 8'h01) begin
                    last_pixel <= {9'd0, upload_address} + {9'd0, remaining};
                end else begin
                    pixel_address <= destination[ADDRESS_BITS-1:0];
                    stride <= opcode == 8'h03 ? WIDTH : 1;
                    if (opcode == 8'h03 && remaining > (120 << RENDER_SCALE)) failed <= 1;
                    if (opcode == 8'h04 && remaining > WIDTH) failed <= 1;
                    distance <= opcode == 8'h03 ? WIDTH * (remaining - 1'b1) : remaining - 1'b1;
                end
                state <= opcode == 8'h01 ? CHECK : RANGE;
            end
            RANGE: begin
                last_pixel <= {1'b0, destination} + {8'd0, distance};
                state <= CHECK;
            end
            CHECK: begin
                if (opcode == 8'h01) begin
                    if (last_pixel > 65536) failed <= 1;
                    state <= UPLOAD;
                end else begin
                    if (destination >= WIDTH * (120 << RENDER_SCALE) ||
                        last_pixel >= WIDTH * (120 << RENDER_SCALE)) failed <= 1;
                    if (opcode == 8'h05)
                        state <= LITERAL;
                    else if (USE_TRIANGLES) begin
                        coord_bits <= destination[ADDRESS_BITS-1:0];
                        coord_left <= ADDRESS_BITS;
                        coord_row <= 0;
                        coord_remainder <= 0;
                        second_triangle <= 0;
                        state <= COORD;
                    end else
                        state <= SAMPLE;
                end
            end
            COORD: begin
                // Convert the linear destination to row and column once per strip.
                coord_bits <= {coord_bits[ADDRESS_BITS-2:0], 1'b0};
                coord_left <= coord_left - 1'b1;
                coord_row <= next_row;
                coord_remainder <= next_remainder;
                if (coord_left == 1) begin
                    if (opcode == 8'h04 && next_remainder + {1'b0, remaining} > WIDTH)
                        failed <= 1;
                    left <= next_remainder;
                    top <= next_row;
                    right <= next_remainder + (opcode == 8'h03 ? 10'd1 : remaining[9:0]);
                    bottom <= next_row + (opcode == 8'h03 ? remaining[9:0] : 10'd1);
                    state <= TRI_START;
                end
            end
            TRI_START: if (triangle_ready) state <= TRI_WAIT;
            TRI_WAIT: begin
                if (fragment_valid) begin
                    if (remaining == 0)
                        failed <= 1;
                    pixel_address <= fragment_address;
                    state <= SAMPLE;
                end else if (triangle_ready) begin
                    if (!second_triangle) begin
                        second_triangle <= 1;
                        state <= TRI_START;
                    end else begin
                        if (remaining != 0)
                            failed <= 1;
                        state <= OPCODE;
                    end
                end
            end
            UPLOAD: if (pop) begin
                remaining <= remaining - 1'b1;
                upload_address <= upload_address + 1'b1;
                if (remaining == 1) state <= OPCODE;
            end
            PALETTE: if (pop) begin
                palette_byte <= palette_byte + 1'b1;
                if (!palette_byte[0]) palette_low <= data;
                if (&palette_byte) state <= OPCODE;
            end
            LITERAL: if (pop) begin
                remaining <= remaining - 1'b1;
                pixel_address <= pixel_address + 1'b1;
                if (remaining == 1) state <= OPCODE;
            end
            SAMPLE: state <= TEXEL;
            TEXEL: state <= SHADE;
            SHADE: state <= LIT;
            LIT: state <= DRAW;
            DRAW: begin
                remaining <= remaining - 1'b1;
                position <= position + step;
                if (USE_TRIANGLES)
                    state <= TRI_WAIT;
                else begin
                    pixel_address <= pixel_address + stride;
                    state <= remaining == 1 ? OPCODE : SAMPLE;
                end
            end
            SWAP: if (presented) state <= OPCODE;
            default: failed <= 1;
        endcase
    end
endmodule

// One independent BRAM per page. Keep the physical cascade unused, as with
// the 320x240 framebuffer. Each page stores 4 KiB and reads in one clock.
module doom_texture_ram(
    input wire clk, reading,
    input wire [15:0] read_address,
    output wire [7:0] read_data,
    input wire writing,
    input wire [15:0] write_address,
    input wire [7:0] write_data
);
    wire [7:0] page_data [0:15];
    wire [15:0] selected;
    genvar page, bit_index;
    generate
        for (page=0; page<16; page=page+1) begin : texture_page
            localparam [3:0] PAGE = page;
            wire page_read = read_address[15:12] == PAGE;
            reg page_selected;
            always @(posedge clk)
                if (reading) page_selected <= page_read;
            assign selected[page] = page_selected;

            doom_texture_page storage(
                .clk(clk), .reading(reading && page_read), .read_address(read_address[11:0]),
                .read_data(page_data[page]), .writing(writing && write_address[15:12] == PAGE),
                .write_address(write_address[11:0]), .write_data(write_data));
        end
        for (bit_index=0; bit_index<8; bit_index=bit_index+1) begin : read_mux
            wire [15:0] page_bits;
            for (page=0; page<16; page=page+1) begin : gate_page
                assign page_bits[page] = selected[page] & page_data[page][bit_index];
            end
            assign read_data[bit_index] = |page_bits;
        end
    endgenerate
endmodule

(* keep_hierarchy = "yes" *)
module doom_texture_page(
    input wire clk, reading,
    input wire [11:0] read_address,
    output reg [7:0] read_data,
    input wire writing,
    input wire [11:0] write_address,
    input wire [7:0] write_data
);
    (* ram_style = "block" *) reg [7:0] words [0:4095];
    always @(posedge clk) begin
        if (reading) read_data <= words[read_address];
        if (writing) words[write_address] <= write_data;
    end
endmodule
