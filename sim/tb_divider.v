`timescale 1ns/1ps
module tb_divider;
    reg clk=0, reset=1, start=0;
    always #5 clk=~clk;
    reg signed [55:0] numerator;
    reg [23:0] denominator;
    wire busy, done;
    wire signed [55:0] quotient;
    setup_divider dut(clk,reset,start,numerator,denominator,busy,done,quotient);
    task check;
        input signed [55:0] n;
        input [23:0] d;
        reg signed [55:0] expected, positive_d;
        integer cycles;
        begin
            positive_d = {32'b0,d};
            expected = d == 0 ? 0 : n / positive_d;
            @(negedge clk); start=1; numerator=n; denominator=d;
            @(negedge clk); start=0;
            cycles=0;
            while (!done && cycles < 57) begin
                @(negedge clk);
                cycles=cycles+1;
            end
            if (!done || busy || quotient !== expected || cycles != (d == 0 ? 0 : 56))
                $fatal(1,"division n=%d d=%d expected=%d got=%d cycles=%d",n,d,expected,quotient,cycles);
        end
    endtask
    integer i;
    initial begin
        repeat (3) @(negedge clk);
        reset=0;
        check(0,5);
        check(100,0);
        check(-100,7);
        check(56'sh80000000000000,1);
        check(56'sh7fffffffffffff,24'hffffff);
        for(i=0;i<100;i=i+1)
            check({$random,$random},$random);
        $display("PASS divider (105 vectors, including signed extrema)");
        $finish;
    end
endmodule
