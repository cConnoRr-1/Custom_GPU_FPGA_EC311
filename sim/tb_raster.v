`timescale 1ns/1ps
module tb_raster;
    reg clk=0, reset=1, valid=0;
    always #5 clk=~clk;
    reg [111:0] a,b,c;
    wire ready, fragment;
    wire [14:0] address;
    wire [15:0] color,depth;
    rasterizer dut(clk,reset,valid,ready,a,b,c,fragment,address,color,depth,1'b0,1'b1);
    function [111:0] vertex;
        input integer x,y,q;
        begin vertex={16'h1234,q,y<<<16,x<<<16}; end
    endfunction
    task submit;
        input [111:0] v0,v1,v2;
        begin
            @(negedge clk); a=v0; b=v1; c=v2; valid=1;
            @(negedge clk); valid=0;
            wait (ready);
            @(negedge clk);
        end
    endtask
    integer seen[0:19199];
    integer i,x,y,expected_coverage;
    always @(posedge clk) if(fragment) begin
        if (color !== 16'h1234 || depth !== 16'h5432 || address >= 19200)
            $fatal(1,"fragment payload at %d, depth %h",address,depth);
        seen[address]=seen[address]+1;
    end
    initial begin
        for(i=0;i<19200;i=i+1) seen[i]=0;
        repeat(3) @(negedge clk); reset=0;

        // Two triangles cover a 5x4 rectangle once, after viewport clipping.
        // The second uses reversed winding.
        submit(vertex(-2,-1,'h5432),vertex(5,-1,'h5432),vertex(5,4,'h5432));
        submit(vertex(-2,-1,'h5432),vertex(-2,4,'h5432),vertex(5,4,'h5432));
        submit(vertex(1,1,'h5432),vertex(2,2,'h5432),vertex(3,3,'h5432));
        submit(vertex(170,0,'h5432),vertex(190,0,'h5432),vertex(180,15,'h5432));
        submit(vertex(0,0,0),vertex(5,0,'h5432),vertex(0,5,'h5432));
        for(i=0;i<19200;i=i+1) begin
            x=i%160; y=i/160;
            expected_coverage=(x<5 && y<4) ? 1 : 0;
            if(seen[i] !== expected_coverage)
                $fatal(1,"coverage at %0d,%0d expected %0d got %0d",x,y,expected_coverage,seen[i]);
            seen[i]=0;
        end
        // Reject a bottom-right triangle, then clip two adjacent triangles
        // to a 3x3 corner. Reorder the vertices to exercise all extrema inputs.
        submit(vertex(170,132,'h5432),vertex(166,136,'h5432),vertex(170,136,'h5432));
        submit(vertex(162,121,'h5432),vertex(157,117,'h5432),vertex(162,117,'h5432));
        submit(vertex(157,117,'h5432),vertex(157,121,'h5432),vertex(162,121,'h5432));
        for(i=0;i<19200;i=i+1) begin
            expected_coverage=(i%160 >= 157 && i/160 >= 117) ? 1 : 0;
            if(seen[i] != expected_coverage)
                $fatal(1,"bottom-right clipping at address %0d",i);
            seen[i]=0;
        end

        submit(vertex(-1024,-1024,'h5432),vertex(1023,-1024,'h5432),vertex(-1024,1023,'h5432));
        for(i=0;i<19200;i=i+1)
            if(seen[i] != 0) $fatal(1,"guard-band triangle leaked coverage");

        // Large positive weighted sum exceeds a signed 48-bit numerator.
        submit(vertex(-1024,-1024,'h5432),vertex(1023,1023,'h5432),vertex(-1024,1023,'h5432));
        for(i=0;i<19200;i=i+1)
            if(seen[i] != ((i/160 > i%160) ? 1 : 0))
                $fatal(1,"guard-band diagonal at %0d",i);
        $display("PASS raster (winding, clipping, top-left ownership, wide setup)");
        $finish;
    end
    initial begin #3000000; $fatal(1,"raster simulation timeout"); end
endmodule
