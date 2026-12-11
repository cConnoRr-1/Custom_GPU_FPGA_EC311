`timescale 1ns/1ps
module gpu_nexys_a7 #(
    parameter BOOT_DEMO = 1,
    parameter PIXEL_DIV = 4,
    parameter CLKS_PER_BIT = 868,
    parameter RENDER_SCALE = 0,
    parameter DOOM_ENABLE = 0,
    parameter DOOM_TRIANGLES = 0,
    parameter CLOCK_HZ = 100000000,
    parameter FPS_OVERLAY = 1
)(
    input wire clk, reset_n, uart_rx,
    output wire uart_tx, hsync, vsync,
    output wire [3:0] red, green, blue
);
    wire [4:0] red565, blue565;
    wire [5:0] green565;
    gpu_board #(
        .BOOT_DEMO(BOOT_DEMO), .RENDER_SCALE(RENDER_SCALE), .PIXEL_DIV(PIXEL_DIV),
        .CLKS_PER_BIT(CLKS_PER_BIT), .DOOM_ENABLE(DOOM_ENABLE),
        .DOOM_TRIANGLES(DOOM_TRIANGLES),
        .CLOCK_HZ(CLOCK_HZ), .FPS_OVERLAY(FPS_OVERLAY)
    ) board(
        .clk(clk), .reset_n(reset_n), .uart_rx(uart_rx), .uart_tx(uart_tx),
        .hsync(hsync), .vsync(vsync), .red(red565), .green(green565), .blue(blue565)
    );
    assign red = red565[4:1];
    assign green = green565[5:2];
    assign blue = blue565[4:1];
endmodule
