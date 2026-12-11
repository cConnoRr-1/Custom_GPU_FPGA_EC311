`timescale 1ns/1ps
module gpu_nexys_a7_50mhz #(
    parameter BOOT_DEMO = 1,
    parameter PIXEL_DIV = 2,
    parameter CLKS_PER_BIT = 434,
    parameter RENDER_SCALE = 0,
    parameter FPS_OVERLAY = 1
)(
    input wire clk, reset_n, uart_rx,
    output wire uart_tx, hsync, vsync,
    output wire [3:0] red, green, blue
);
    wire feedback_raw, feedback_clk, pll_output, pll_locked, gpu_clk;
    // Nexys A7 input: 100 MHz. PLL VCO: 1 GHz. GPU clock: 50 MHz.
    PLLE2_BASE #(
        .CLKIN1_PERIOD(10.0),
        .DIVCLK_DIVIDE(1),
        .CLKFBOUT_MULT(10),
        .CLKOUT0_DIVIDE(20)
    ) core_pll(
        .CLKIN1(clk), .CLKFBIN(feedback_clk), .CLKFBOUT(feedback_raw),
        .CLKOUT0(pll_output), .LOCKED(pll_locked), .RST(!reset_n), .PWRDWN(1'b0)
    );
    BUFG feedback_buffer(.I(feedback_raw), .O(feedback_clk));
    BUFG gpu_clock_buffer(.I(pll_output), .O(gpu_clk));

    // The existing board reset synchronizer releases reset on the GPU clock.
    gpu_nexys_a7 #(
        .BOOT_DEMO(BOOT_DEMO), .RENDER_SCALE(RENDER_SCALE), .PIXEL_DIV(PIXEL_DIV), .CLKS_PER_BIT(CLKS_PER_BIT),
        .CLOCK_HZ(50000000), .FPS_OVERLAY(FPS_OVERLAY)
    ) video(
        .clk(gpu_clk), .reset_n(reset_n && pll_locked),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .hsync(hsync), .vsync(vsync),
        .red(red), .green(green), .blue(blue)
    );
endmodule
