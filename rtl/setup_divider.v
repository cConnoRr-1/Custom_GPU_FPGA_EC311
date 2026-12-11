`timescale 1ns/1ps
// Signed numerator / positive denominator, truncating toward zero.
module setup_divider(
    input wire clk, reset, start,
    input wire signed [55:0] numerator,
    input wire [23:0] denominator,
    output reg busy, done,
    output reg signed [55:0] quotient
);
    reg [55:0] bits;
    reg [24:0] remainder;
    reg [23:0] divisor;
    reg [5:0] left;
    reg negative;
    wire [24:0] trial = {remainder[23:0], bits[55]};
    wire fits = trial >= {1'b0, divisor};
    wire [55:0] next_bits = {bits[54:0], fits};

    always @(posedge clk) begin
        done <= 0;
        if (reset) begin
            busy <= 0;
            quotient <= 0;
        end else if (start && !busy) begin
            if (denominator == 0) begin
                quotient <= 0;
                done <= 1;
            end else begin
                busy <= 1;
                left <= 56;
                negative <= numerator[55];
                bits <= numerator[55] ? -numerator : numerator;
                divisor <= denominator;
                remainder <= 0;
            end
        end else if (busy) begin
            bits <= next_bits;
            remainder <= fits ? trial - {1'b0, divisor} : trial;
            left <= left - 1'b1;
            if (left == 1) begin
                quotient <= negative ? -next_bits : next_bits;
                busy <= 0;
                done <= 1;
            end
        end
    end
endmodule
