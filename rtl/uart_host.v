`timescale 1ns/1ps
// Request (7 bytes): A5, address low, {write,000,address high}, data LE32.
// Response (5 bytes): 5A accepted / E1 unavailable, then read data LE32.
module uart_host #(
    parameter CLKS_PER_BIT = 868,
    parameter DOOM_ENABLE = 0
)(
    input wire clk, reset, rx,
    output wire tx,
    output wire host_valid, host_write,
    output wire [11:0] host_address,
    output wire [31:0] host_wdata,
    input wire host_ready,
    input wire [31:0] host_rdata,
    output reg doom_active,
    output wire [7:0] doom_data,
    output wire doom_valid, doom_bad,
    input wire [7:0] doom_reply,
    input wire doom_reply_valid
);
    localparam TICK_WIDTH = $clog2(CLKS_PER_BIT);
    (* ASYNC_REG = "TRUE" *) reg [1:0] rx_sync;
    reg [TICK_WIDTH-1:0] rx_ticks, tx_ticks;
    reg [3:0] rx_bit;
    reg [7:0] byte_data;
    reg byte_valid, bad_stop;
    always @(posedge clk) begin
        if (reset) begin
            rx_sync <= 2'b11;
            rx_bit <= 0;
            byte_valid <= 0;
            bad_stop <= 0;
        end else begin
            rx_sync <= {rx_sync[0], rx};
            byte_valid <= 0;
            bad_stop <= 0;
            if (rx_bit == 0) begin
                if (!rx_sync[1]) begin
                    rx_ticks <= CLKS_PER_BIT/2-1;
                    rx_bit <= 1;
                end
            end else if (rx_ticks != 0)
                rx_ticks <= rx_ticks - 1'b1;
            else begin
                rx_ticks <= CLKS_PER_BIT-1;
                if (rx_bit == 1 && rx_sync[1])
                    rx_bit <= 0;
                else if (rx_bit == 10) begin
                    byte_valid <= rx_sync[1];
                    bad_stop <= !rx_sync[1];
                    rx_bit <= 0;
                end else begin
                    if (rx_bit >= 2)
                        byte_data <= {rx_sync[1], byte_data[7:1]};
                    rx_bit <= rx_bit + 1'b1;
                end
            end
        end
    end

    localparam TIMEOUT = CLKS_PER_BIT*30;
    reg [$clog2(TIMEOUT+1)-1:0] idle_ticks;
    reg [2:0] received;
    reg [47:0] request;
    reg [5:0] tx_left;
    reg [49:0] tx_bits;
    assign host_valid = !doom_active && received == 7 && tx_left == 0;
    assign doom_data = byte_data;
    assign doom_valid = doom_active && byte_valid;
    assign doom_bad = doom_active && bad_stop;
    assign host_write = request[15];
    assign host_address = {request[11:8], request[7:0]};
    assign host_wdata = request[47:16];
    assign tx = tx_left == 0 ? 1'b1 : tx_bits[0];

    function [9:0] uart_frame;
        input [7:0] value;
        begin
            uart_frame = {1'b1, value, 1'b0};
        end
    endfunction

    wire [31:0] reply = host_ready && !host_write ? host_rdata : 32'd0;
    always @(posedge clk) begin
        if (reset) begin
            received <= 0;
            idle_ticks <= 0;
            tx_left <= 0;
            doom_active <= 0;
        end else if (doom_active && doom_reply_valid && tx_left == 0) begin
            tx_bits <= {40'hffffffffff, uart_frame(doom_reply)};
            tx_ticks <= CLKS_PER_BIT-1;
            tx_left <= 10;
        end else if (host_valid) begin
            received <= 0;
            tx_bits <= {uart_frame(reply[31:24]), uart_frame(reply[23:16]),
                        uart_frame(reply[15:8]), uart_frame(reply[7:0]),
                        uart_frame(host_ready ? 8'h5a : 8'he1)};
            tx_ticks <= CLKS_PER_BIT-1;
            tx_left <= 50;
        end else if (tx_left != 0) begin
            if (tx_ticks != 0)
                tx_ticks <= tx_ticks - 1'b1;
            else begin
                tx_bits <= {1'b1, tx_bits[49:1]};
                tx_ticks <= CLKS_PER_BIT-1;
                tx_left <= tx_left - 1'b1;
            end
        end else if (doom_active) begin
            received <= 0;
        end else if (bad_stop) begin
            received <= 0;
            idle_ticks <= 0;
        end else if (byte_valid) begin
            idle_ticks <= 0;
            if (received == 0) begin
                if (byte_data == 8'ha5)
                    received <= 1;
                else if (DOOM_ENABLE && byte_data == 8'hd0)
                    doom_active <= 1;
            end else begin
                request[(received-3'd1)*8 +: 8] <= byte_data;
                received <= received + 1'b1;
            end
        end else if (received != 0) begin
            if (idle_ticks == TIMEOUT-1)
                received <= 0;
            else
                idle_ticks <= idle_ticks + 1'b1;
        end
    end
endmodule
