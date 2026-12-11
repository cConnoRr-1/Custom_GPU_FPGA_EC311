`timescale 1ns/1ps
// Behavioral model for the clock divider used by the board test.
// Vivado uses the actual Xilinx primitives for the hardware build.
module BUFG(input wire I, output wire O);
    assign O=I;
endmodule

module PLLE2_BASE #(
    parameter real CLKIN1_PERIOD=0.0,
    parameter CLKFBOUT_MULT=5, DIVCLK_DIVIDE=1, CLKOUT0_DIVIDE=1
)(
    input wire CLKIN1, CLKFBIN, RST, PWRDWN,
    output wire CLKFBOUT,
    output reg CLKOUT0, LOCKED
);
    reg [2:0] lock_ticks;
    initial begin
        CLKOUT0=0;
        LOCKED=0;
        lock_ticks=0;
        if (CLKIN1_PERIOD != 10.0 || DIVCLK_DIVIDE*CLKOUT0_DIVIDE != 2*CLKFBOUT_MULT)
            $fatal(1,"clock model requires a 100 MHz input and 50 MHz output");
    end
    assign CLKFBOUT=CLKIN1;
    always @(posedge CLKIN1 or posedge RST or posedge PWRDWN) begin
        if (RST || PWRDWN) begin
            CLKOUT0 <= 0;
            LOCKED <= 0;
            lock_ticks <= 0;
        end else begin
            CLKOUT0 <= !CLKOUT0;
            if (!LOCKED) begin
                lock_ticks <= lock_ticks + 1'b1;
                if (lock_ticks == 7)
                    LOCKED <= 1;
            end
        end
    end
endmodule
