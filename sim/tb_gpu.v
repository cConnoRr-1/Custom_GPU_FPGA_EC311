`timescale 1ns/1ps
module tb_gpu;
    reg clk=0, reset=1, valid=0, write=0;
    always #5 clk=~clk;
    reg [11:0] addr=0;
    reg [31:0] wdata=0;
    wire ready,busy,fault,initialized;
    wire [31:0] rdata;
    gpu_top dut(.clk(clk),.reset(reset),.host_valid(valid),.host_write(write),
        .host_address(addr),.host_wdata(wdata),.host_ready(ready),.host_rdata(rdata),
        .busy(busy),.fault(fault),.initialized(initialized),.hsync(),.vsync(),
        .red(),.green(),.blue());

    task write_word;
        input [11:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            valid=1; write=1; addr=address; wdata=data;
            #1;
            if(!ready) $fatal(1,"host write unexpectedly stalled");
            @(negedge clk); valid=0; write=0;
        end
    endtask

    task vertex;
        input integer index,x,y,q,c;
        begin
            write_word(12'h400+4*index,x<<<16);
            write_word(12'h401+4*index,y<<<16);
            write_word(12'h402+4*index,q);
            write_word(12'h403+4*index,c);
        end
    endtask

    function [15:0] front_color;
        input integer index;
        begin
            front_color = dut.front_bank ? dut.buffers.compact.colors_alt[index] : dut.buffers.compact.colors[index];
        end
    endfunction

    task pixel;
        input integer x,y;
        input [15:0] expected_color, expected_depth;
        integer index;
        begin
            index=y*160+x;
            if(front_color(index) !== expected_color ||
               dut.buffers.compact.depths[index] !== expected_depth)
                $fatal(1,"pixel (%d,%d)=%h/%h expected %h/%h",x,y,
                    front_color(index),dut.buffers.compact.depths[index],expected_color,expected_depth);
        end
    endtask

    reg [31:0] shader[0:255];
    integer i,fd;
    initial begin
        $readmemh("demo/screen_shader.hex",shader);
        repeat(4) @(negedge clk); reset=0;
        wait(!busy);
        @(negedge clk);
        if(fault || !initialized) $fatal(1,"boot cube draw");
        fd=$fopen("build/cube_frame.txt","w");
        if (!fd) $fatal(1,"frame dump");
        for(i=0;i<19200;i=i+1)
            $fdisplay(fd,"%04x %04x",front_color(i),dut.buffers.compact.depths[i]);
        $fclose(fd);

        for(i=0;i<5;i=i+1) write_word(i,shader[i]);
        write_word('h800,32'h00020000);
        write_word('hf02,32'h000007e0);
        vertex(0,10,10,'h2000,'hf800);
        vertex(1,26,10,'h6000,'hf800);
        vertex(2,10,26,'h2000,'hf800);
        vertex(3,10,10,'h4000,'h001f);
        vertex(4,10,26,'h4000,'h001f);
        vertex(5,26,10,'h4000,'h001f);
        write_word('hf00,6);
        write_word('hf01,1);
        addr=12'hf03;
        #1;
        if(rdata !== 32'd5 || !ready) $fatal(1,"status during draw");
        wait(!busy);
        @(negedge clk);
        if(fault) $fatal(1,"host draw fault");
        pixel(10,10,'h07e0,0);
        pixel(12,10,'h001f,'h4000);
        pixel(20,10,'hf800,'h4000);
        pixel(24,10,'hf800,'h5000);
        pixel(27,12,'h07e0,0);

        write_word('hf00,4);
        write_word('hf01,1);
        if(!fault || busy) $fatal(1,"invalid vertex count accepted");
        write_word('hf01,2);
        wait(!busy);
        @(negedge clk);
        if(fault) $fatal(1,"clear failed to reset fault");
        pixel(24,10,'h07e0,0);

        write_word('hf00,6);
        write_word('hf02,32'h0000f81f);
        write_word(0,32'hfc000000);
        write_word('hf01,1);
        wait(!busy);
        @(negedge clk);
        if(!fault) $fatal(1,"missing EXPORT fault");
        if (front_color(1624) !== 16'h07e0)
            $fatal(1,"faulted draw changed the presented frame");
        $display("PASS GPU (boot cube, runtime shader/data/uniforms, tail lanes, gradients and faults)");
        $finish;
    end
    initial begin #100000000; $fatal(1,"GPU simulation timeout"); end
endmodule
