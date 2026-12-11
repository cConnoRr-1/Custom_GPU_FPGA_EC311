`timescale 1ns/1ps
module vga_scanout #(
    parameter PIXEL_DIV = 4,
    parameter RENDER_SCALE = 0,
    parameter CLOCK_HZ = 100000000,
    parameter FPS_OVERLAY = 0
)(
    input wire clk, reset, initialized,
    output wire [14+2*RENDER_SCALE:0] address,
    input wire [15:0] color,
    output reg hsync, vsync,
    output reg [4:0] red,
    output reg [5:0] green,
    output reg [4:0] blue,
    output wire vblank_start,
    input wire frame_presented
);
    localparam DIV_WIDTH = PIXEL_DIV > 1 ? $clog2(PIXEL_DIV) : 1;
    localparam ADDRESS_BITS = 15 + 2*RENDER_SCALE;
    localparam UPSCALE_SHIFT = 2 - RENDER_SCALE;
    reg [DIV_WIDTH-1:0] prescale;
    reg [9:0] x, y;
    wire active = x < 640 && y < 480;
    wire [ADDRESS_BITS-1:0] row = y >> UPSCALE_SHIFT;
    wire [ADDRESS_BITS-1:0] col = x >> UPSCALE_SHIFT;
    assign vblank_start = prescale == PIXEL_DIV-1 && x == 799 && y == 479;
    assign address = active ? (row << (7+RENDER_SCALE)) + (row << (5+RENDER_SCALE)) + col : 0;

    wire hud_active;
    wire [15:0] hud_color;
    generate if (FPS_OVERLAY) begin : overlay
        fps_overlay #(.CLOCK_HZ(CLOCK_HZ)) hud(
            .clk(clk), .reset(reset), .frame_presented(frame_presented),
            .vblank_start(vblank_start), .x(x), .y(y),
            .active(hud_active), .color(hud_color));
    end else begin : no_overlay
        assign hud_active = 0;
        assign hud_color = 0;
    end endgenerate

    always @(posedge clk) begin
        if (reset) begin
            prescale <= 0;
            x <= 0;
            y <= 0;
            hsync <= 1;
            vsync <= 1;
            {red, green, blue} <= 0;
        end else if (prescale == PIXEL_DIV-1) begin
            prescale <= 0;
            hsync <= !(x >= 656 && x < 752);
            vsync <= !(y >= 490 && y < 492);
            {red, green, blue} <= active && initialized ? (hud_active ? hud_color : color) : 16'd0;
            if (x == 799) begin
                x <= 0;
                y <= y == 524 ? 10'd0 : y + 1'b1;
            end else
                x <= x + 1'b1;
        end else
            prescale <= prescale + 1'b1;
    end
endmodule
