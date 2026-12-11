`timescale 1ns/1ps
module tb_highres;
    reg clk=0, reset=1;
    always #5 clk=~clk;
    wire initialized, busy, fault;
    wire [15:0] rgb;
    gpu_top #(.RENDER_SCALE(1)) dut(
        .clk(clk), .reset(reset), .host_valid(1'b0), .host_write(1'b0),
        .host_address(12'b0), .host_wdata(32'b0), .host_ready(), .host_rdata(),
        .busy(busy), .fault(fault), .initialized(initialized), .hsync(), .vsync(),
        .red(rgb[15:11]), .green(rgb[10:5]), .blue(rgb[4:0]));

    reg [16:0] sample_address;
    reg [15:0] presented_colors [0:76799];
    integer i,fd;
    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        wait(initialized && !busy);
        @(negedge clk);
        if (fault) $fatal(1,"high-res boot draw fault");
        fd=$fopen("build/cube_frame_320.txt","w");
        if (!fd) $fatal(1,"could not open high-res frame dump");

        // Read both planes through the real bank muxes. A zero-depth
        // probe cannot pass the strict depth test and change the frame.
        force dut.buffers.display_address = sample_address;
        force dut.buffers.draw_address = sample_address;
        force dut.buffers.draw_depth = 16'd0;
        force dut.buffers.fragment = 1'b1;
        for (i=0; i<76800; i=i+1) begin
            sample_address=i;
            repeat(2) @(posedge clk);
            #1;
            presented_colors[i]=dut.buffers.display_color;
            $fdisplay(fd,"%04x %04x",dut.buffers.display_color,dut.buffers.old_depth);
        end
        if (presented_colors[76799] !== 16'h0843 || dut.buffers.old_depth !== 16'd0)
            $fatal(1,"last high-res pixel was not cleared");
        release dut.buffers.display_address;
        release dut.buffers.draw_address;
        release dut.buffers.draw_depth;
        release dut.buffers.fragment;
        $fclose(fd);

        // At this point the complete first frame is presented. Read an
        // active scanline through the cube, including the right edge.
        wait (dut.scanout.y == 240 && dut.scanout.x == 0 && dut.scanout.prescale == 0);
        for (i=0; i<640; i=i+1) begin
            repeat(4) @(posedge clk);
            #1;
            if (rgb !== presented_colors[120*320+i/2])
                $fatal(1,"high-res VGA pixel %0d at y=240",i);
        end
        $display("PASS 320x240 GPU (boot draw, 76,800 buffer addresses, 2x VGA scanout)");
        $finish;
    end
    initial begin #35000000; $fatal(1,"high-res simulation timeout"); end
endmodule
