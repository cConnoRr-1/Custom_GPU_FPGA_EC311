`timescale 1ns/1ps
module primitive_assembly(
    input wire clk, reset, flush,
    input wire valid,
    output wire ready,
    input wire [111:0] vertex,
    output wire triangle_valid,
    input wire triangle_ready,
    output reg [111:0] v0, v1, v2
);
    reg [1:0] count;
    assign ready = count != 3;
    assign triangle_valid = count == 3;

    always @(posedge clk) begin
        if (reset || flush)
            count <= 0;
        else if (triangle_valid && triangle_ready)
            count <= 0;
        else if (valid && ready) begin
            case (count)
                0: v0 <= vertex;
                1: v1 <= vertex;
                2: v2 <= vertex;
                default: ;
            endcase
            count <= count + 1'b1;
        end
    end
endmodule
