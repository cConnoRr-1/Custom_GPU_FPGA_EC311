`timescale 1ns/1ps
module gpu_board #(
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
    output wire uart_tx,
    output wire hsync, vsync,
    output wire [4:0] red,
    output wire [5:0] green,
    output wire [4:0] blue
);
    (* ASYNC_REG = "TRUE" *) reg [1:0] reset_pipe;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n)
            reset_pipe <= 2'b11;
        else
            reset_pipe <= {reset_pipe[0], 1'b0};
    end
    wire reset = reset_pipe[1];
    wire valid, write, ready;
    wire [11:0] address;
    wire [31:0] wdata, rdata;
    wire doom_active, doom_valid, doom_bad, doom_reply_valid;
    wire [7:0] doom_data, doom_reply;
    uart_host #(.CLKS_PER_BIT(CLKS_PER_BIT), .DOOM_ENABLE(DOOM_ENABLE)) transport(
        .clk(clk), .reset(reset), .rx(uart_rx), .tx(uart_tx),
        .host_valid(valid), .host_write(write), .host_address(address),
        .host_wdata(wdata), .host_ready(ready), .host_rdata(rdata),
        .doom_active(doom_active), .doom_data(doom_data),
        .doom_valid(doom_valid), .doom_bad(doom_bad),
        .doom_reply(doom_reply), .doom_reply_valid(doom_reply_valid));
    gpu_top #(.BOOT_DEMO(BOOT_DEMO), .RENDER_SCALE(RENDER_SCALE), .PIXEL_DIV(PIXEL_DIV),
              .DOOM_ENABLE(DOOM_ENABLE), .DOOM_TRIANGLES(DOOM_TRIANGLES),
              .CLOCK_HZ(CLOCK_HZ), .FPS_OVERLAY(FPS_OVERLAY)) gpu(
        .clk(clk), .reset(reset), .host_valid(valid), .host_write(write),
        .host_address(address), .host_wdata(wdata), .host_ready(ready), .host_rdata(rdata),
        .busy(), .fault(), .initialized(), .hsync(hsync), .vsync(vsync),
        .red(red), .green(green), .blue(blue),
        .doom_active(doom_active), .doom_data(doom_data),
        .doom_valid(doom_valid), .doom_bad(doom_bad),
        .doom_reply(doom_reply), .doom_reply_valid(doom_reply_valid));
endmodule
