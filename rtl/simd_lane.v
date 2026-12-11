`timescale 1ns/1ps
module simd_lane #(
    parameter RECIP_FILE = "demo/recip.hex"
)(
    input wire clk, init, read_operands, multiply_parts, combine_parts, calculate, commit,
    input wire [31:0] instruction,
    input wire [127:0] vertex,
    input wire [255:0] uniforms,
    output wire [111:0] vertex_out
);
    reg [31:0] registers [0:31];
    reg [16:0] reciprocal [0:255];
    initial $readmemh(RECIP_FILE, reciprocal);

    wire [5:0] op = instruction[31:26];
    wire [4:0] rd = instruction[25:21];
    reg signed [31:0] a, b;
    // Split the signed multiply into four independently registered products.
    // The lower halves are unsigned, so prepend a zero for signed multiplication.
    wire signed [15:0] a_hi = a[31:16];
    wire signed [15:0] b_hi = b[31:16];
    wire signed [16:0] a_lo = {1'b0, a[15:0]};
    wire signed [16:0] b_lo = {1'b0, b[15:0]};
    reg [31:0] low_low, high_low, low_high;
    reg [15:0] high_high;

    // Only product bits [47:0] are used. From bit 16 onward, the
    // high-high and low-low contributions occupy disjoint 16-bit halves.
    reg [31:0] cross_sum, outer_halves;
    reg [15:0] product_low;
    wire [31:0] product_middle = cross_sum + outer_halves;
    reg [31:0] writeback;
    wire [16:0] recip_value = reciprocal[a[18:11]];
    reg [31:0] result;
    integer i;

    assign vertex_out = {registers[4][15:0], registers[13], registers[21], registers[20]};

    always @* begin
        case (op)
            6'h01: result = a + b;
            6'h02: result = a - b;
            6'h03: result = {product_middle[15:0], product_low};
            6'h04: result = product_middle;
            6'h05: result = {{16{instruction[15]}}, instruction[15:0]};
            6'h06: result = {instruction[15:0], 16'b0};
            6'h07: result = a | {16'b0, instruction[15:0]};
            6'h08: result = a >>> instruction[4:0];
            6'h09: result = a <<< instruction[4:0];
            6'h0a: result = (a >= 32'sh00010000 && a < 32'sh00080000)
                          ? {15'b0, recip_value} : 32'b0;
            6'h0b: result = a & b;
            6'h0c: result = a ^ b;
            default: result = 0;
        endcase
    end

    always @(posedge clk) begin
        if (read_operands) begin
            a <= registers[instruction[20:16]];
            b <= registers[instruction[15:11]];
        end
        if (multiply_parts && (op == 6'h03 || op == 6'h04)) begin
            low_low <= a_lo * b_lo;
            high_low <= a_hi * b_lo;
            low_high <= a_lo * b_hi;
            high_high <= a_hi * b_hi;
        end
        if (combine_parts) begin
            cross_sum <= high_low + low_high;
            outer_halves <= {high_high, low_low[31:16]};
            product_low <= low_low[15:0];
        end
        if (calculate)
            writeback <= result;
    end

    always @(posedge clk) begin
        if (init) begin
            for (i = 0; i < 32; i = i + 1) begin
                if (i >= 24)
                    registers[i] <= uniforms[(i-24)*32 +: 32];
                else if (i >= 1 && i <= 4)
                    registers[i] <= vertex[(i-1)*32 +: 32];
                else
                    registers[i] <= 0;
            end
        end else if (commit && rd != 0 && op >= 1 && op <= 12) begin
            registers[rd] <= writeback;
        end
    end
endmodule
