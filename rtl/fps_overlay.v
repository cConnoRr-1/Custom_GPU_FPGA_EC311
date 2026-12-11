`timescale 1ns/1ps
module fps_overlay #(
    parameter CLOCK_HZ = 100000000
)(
    input wire clk, reset,
    input wire frame_presented, vblank_start,
    input wire [9:0] x, y,
    output wire active,
    output wire [15:0] color
);
    localparam TIMER_WIDTH = CLOCK_HZ > 1 ? $clog2(CLOCK_HZ) : 1;
    localparam [TIMER_WIDTH-1:0] LAST_TICK = CLOCK_HZ - 1;
    reg [TIMER_WIDTH-1:0] ticks;
    reg [7:0] frame_count, measured_fps, visible_fps;

    // Count in decimal so scanout never has to divide by ten.
    wire [7:0] incremented = frame_count == 8'h99 ? frame_count :
        frame_count[3:0] == 4'd9 ? {frame_count[7:4] + 4'd1, 4'd0} :
                                  frame_count + 8'd1;
    wire [7:0] next_count = frame_presented ? incremented : frame_count;

    always @(posedge clk) begin
        if (reset) begin
            ticks <= 0;
            frame_count <= 0;
            measured_fps <= 0;
            visible_fps <= 0;
        end else begin
            if (ticks == LAST_TICK) begin
                ticks <= 0;
                frame_count <= 0;
                measured_fps <= next_count;
            end else begin
                ticks <= ticks + 1'b1;
                frame_count <= next_count;
            end
            // Hold the digits constant throughout the visible scan.
            if (vblank_start)
                visible_fps <= ticks == LAST_TICK ? next_count : measured_fps;
        end
    end

    function [4:0] font_row;
        input [3:0] glyph;
        input [2:0] row;
        reg [34:0] bitmap;
        begin
            case (glyph)
                4'd0:  bitmap = {5'b01110, 5'b10001, 5'b10011, 5'b10101, 5'b11001, 5'b10001, 5'b01110};
                4'd1:  bitmap = {5'b00100, 5'b01100, 5'b00100, 5'b00100, 5'b00100, 5'b00100, 5'b01110};
                4'd2:  bitmap = {5'b01110, 5'b10001, 5'b00001, 5'b00010, 5'b00100, 5'b01000, 5'b11111};
                4'd3:  bitmap = {5'b11110, 5'b00001, 5'b00001, 5'b01110, 5'b00001, 5'b00001, 5'b11110};
                4'd4:  bitmap = {5'b00010, 5'b00110, 5'b01010, 5'b10010, 5'b11111, 5'b00010, 5'b00010};
                4'd5:  bitmap = {5'b11111, 5'b10000, 5'b10000, 5'b11110, 5'b00001, 5'b00001, 5'b11110};
                4'd6:  bitmap = {5'b01110, 5'b10000, 5'b10000, 5'b11110, 5'b10001, 5'b10001, 5'b01110};
                4'd7:  bitmap = {5'b11111, 5'b00001, 5'b00010, 5'b00100, 5'b01000, 5'b01000, 5'b01000};
                4'd8:  bitmap = {5'b01110, 5'b10001, 5'b10001, 5'b01110, 5'b10001, 5'b10001, 5'b01110};
                4'd9:  bitmap = {5'b01110, 5'b10001, 5'b10001, 5'b01111, 5'b00001, 5'b00001, 5'b01110};
                4'd10: bitmap = {5'b11111, 5'b10000, 5'b10000, 5'b11110, 5'b10000, 5'b10000, 5'b10000};  // F
                4'd11: bitmap = {5'b11110, 5'b10001, 5'b10001, 5'b11110, 5'b10000, 5'b10000, 5'b10000};  // P
                4'd12: bitmap = {5'b01111, 5'b10000, 5'b10000, 5'b01110, 5'b00001, 5'b00001, 5'b11110};  // S
                default: bitmap = 0;
            endcase
            case (row)
                0: font_row = bitmap[34:30];
                1: font_row = bitmap[29:25];
                2: font_row = bitmap[24:20];
                3: font_row = bitmap[19:15];
                4: font_row = bitmap[14:10];
                5: font_row = bitmap[9:5];
                6: font_row = bitmap[4:0];
                default: font_row = 0;
            endcase
        end
    endfunction

    // The 2x glyph rows begin at scanline 12.
    wire [2:0] glyph_y = (y - 10'd12) >> 1;
    wire text_y = y >= 12 && y < 26;
    reg [4:0] f_pixels, p_pixels, s_pixels, tens_pixels, ones_pixels;
    // Prepare each glyph row on the left edge before the scan reaches the HUD.
    always @(posedge clk) begin
        if (reset)
            {f_pixels, p_pixels, s_pixels, tens_pixels, ones_pixels} <= 0;
        else if (x == 0) begin
            f_pixels <= font_row(4'd10, glyph_y);
            p_pixels <= font_row(4'd11, glyph_y);
            s_pixels <= font_row(4'd12, glyph_y);
            tens_pixels <= font_row(visible_fps[7:4], glyph_y);
            ones_pixels <= font_row(visible_fps[3:0], glyph_y);
        end
    end

    reg [4:0] glyph_pixels;
    always @* begin
        case (x[6:4])
            1: glyph_pixels = f_pixels;
            2: glyph_pixels = p_pixels;
            3: glyph_pixels = s_pixels;
            5: glyph_pixels = tens_pixels;
            6: glyph_pixels = ones_pixels;
            default: glyph_pixels = 0;
        endcase
    end

    reg ink;
    always @* begin
        case (x[3:1])
            1: ink = glyph_pixels[4];
            2: ink = glyph_pixels[3];
            3: ink = glyph_pixels[2];
            4: ink = glyph_pixels[1];
            5: ink = glyph_pixels[0];
            default: ink = 0;
        endcase
    end

    assign active = x >= 528 && x < 632 && y >= 8 && y < 32;
    assign color = text_y && ink ? 16'hffff : 16'h0000;
endmodule
