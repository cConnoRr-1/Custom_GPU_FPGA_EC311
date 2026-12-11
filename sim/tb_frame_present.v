`timescale 1ns/1ps
module tb_frame_present;
    reg clk=0, reset=1, valid=0, protect_frame=0;
    always #5 clk=~clk;
    reg [11:0] addr;
    reg [31:0] wdata;
    wire ready,busy,initialized;
    wire [15:0] rgb;
    gpu_top #(.BOOT_DEMO(0)) dut(
        .clk(clk), .reset(reset), .host_valid(valid), .host_write(1'b1),
        .host_address(addr), .host_wdata(wdata), .host_ready(ready), .host_rdata(),
        .busy(busy), .fault(), .initialized(initialized), .hsync(), .vsync(),
        .red(rgb[15:11]), .green(rgb[10:5]), .blue(rgb[4:0]));

    task write_word;
        input [11:0] address;
        input [31:0] data;
        begin
            @(negedge clk);
            if (!ready) $fatal(1,"host busy before write");
            addr=address; wdata=data; valid=1;
            @(negedge clk); valid=0;
        end
    endtask

    task at_pixel;
        input integer x, y;
        begin
            wait (dut.scanout.x == x && dut.scanout.y == y &&
                  dut.scanout.prescale == 0);
            #1;
        end
    endtask

    // Compare every active VGA pixel from the request through the end
    // of the visible frame. x is already the next pixel after scanout.
    always @(negedge clk)
        if (protect_frame && dut.scanout.y < 480 &&
            dut.scanout.x > 0 && dut.scanout.x <= 640 && rgb !== 16'h0843)
            $fatal(1,"partial redraw visible at VGA pixel %0d,%0d",
                   dut.scanout.x-1,dut.scanout.y);

    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        wait (initialized && !busy);
        at_pixel(32,0);
        if (rgb !== 16'h0843) $fatal(1,"initial frame color");
        protect_frame=1;
        write_word(12'hf02,16'h07e0);
        write_word(12'hf01,2);
        at_pixel(100,0);
        if (rgb !== 16'h0843) $fatal(1,"visible frame was overwritten during redraw");
        if (!busy) $fatal(1,"redraw completed before presenting");
        at_pixel(639,479);
        if (rgb !== 16'h0843) $fatal(1,"old frame changed before vertical blank");
        wait (!busy);
        protect_frame=0;
        if (dut.scanout.y != 480) $fatal(1,"presentation did not occur in vertical blank");
        at_pixel(1,0);
        if (rgb !== 16'h07e0) $fatal(1,"first pixel of presented frame was stale");
        at_pixel(100,0);
        if (rgb !== 16'h07e0) $fatal(1,"new frame did not present");
        $display("PASS frame presentation (visible frame held through redraw, new frame starts after vertical blank)");
        $finish;
    end
    initial begin #45000000; $fatal(1,"frame presentation simulation timeout"); end
endmodule
