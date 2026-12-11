`timescale 1ns/1ps
module tb_vga;
    reg clk=0, reset=1;
    always #5 clk=~clk;
    wire [14:0] address;
    wire hsync, vsync, vblank_start;
    wire [15:0] rgb;
    reg [15:0] color;
    vga_scanout dut(clk,reset,1'b1,address,color,hsync,vsync,rgb[15:11],rgb[10:5],rgb[4:0],vblank_start,1'b0);
    function [15:0] pattern;
        input [14:0] a;
        begin pattern={a,1'b1}; end
    endfunction
    always @(posedge clk) color<=pattern(address);
    integer x,y,n;
    integer blanks=0;
    always @(posedge clk) if (vblank_start) begin
        if (dut.x != 799 || dut.y != 479 || dut.prescale != 3)
            $fatal(1,"vertical blank start at the wrong pixel");
        blanks=blanks+1;
    end
    initial begin
        repeat(2) @(negedge clk);
        reset=0;
        for (n=0;n<=800*525;n=n+1) begin
            repeat(4) @(negedge clk);
            x=n%800;
            y=(n/800)%525;
            if (hsync !== !(x>=656 && x<752) || vsync !== !(y>=490 && y<492))
                $fatal(1,"sync at %0d,%0d",x,y);
            if (rgb !== ((x<640 && y<480) ? pattern((y/4)*160+x/4) : 16'd0))
                $fatal(1,"scanout at %0d,%0d got %h",x,y,rgb);
        end
        if (blanks != 1) $fatal(1,"expected one vertical blank start per frame");
        $display("PASS VGA (entire 800x525 timing frame, RGB and wrap)");
        $finish;
    end
endmodule
