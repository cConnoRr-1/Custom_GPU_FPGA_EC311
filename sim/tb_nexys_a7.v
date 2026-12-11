`timescale 1ns/1ps
module tb_nexys_a7;
    reg clk=0, reset_n=1;
    always #5 clk=~clk;
    wire uart_tx, hsync, vsync;
    wire [3:0] red, green, blue;
    gpu_nexys_a7 dut(clk,reset_n,1'b1,uart_tx,hsync,vsync,red,green,blue);

    initial begin
        @(negedge clk);
        reset_n=0;
        repeat(4) @(negedge clk);
        if ({red,green,blue} !== 12'h000 || uart_tx !== 1'b1)
            $fatal(1,"Nexys reset did not blank VGA and idle UART");
        reset_n=1;
        repeat(4) @(negedge clk);
        wait (dut.board.gpu.initialized && !dut.board.gpu.busy);
        if (dut.board.gpu.fault)
            $fatal(1,"Nexys demo reported a fault");
        // Check a complete stable line after rendering, sampling the middle
        // core clock in each VGA pixel. Addresses come from display timing.
        wait (dut.board.gpu.scanout.x == 0 &&
              dut.board.gpu.scanout.y == 240 && dut.board.gpu.scanout.prescale == 0);
        check_line;
        $display("PASS Nexys A7 (reset, cube boot, VGA DAC bits and sync)");
        $finish;
    end

    task check_line;
        integer x, shaded;
        reg [15:0] rgb565;
        reg [11:0] expected;
        begin
            shaded=0;
            for (x=0; x<800; x=x+1) begin
                repeat(4) @(posedge clk);
                #1;
                rgb565 = x < 640 ? (dut.board.gpu.front_bank ? dut.board.gpu.buffers.compact.colors_alt[60*160 + x/4] : dut.board.gpu.buffers.compact.colors[60*160 + x/4]) : 16'd0;
                expected={rgb565[15:12],rgb565[10:7],rgb565[4:1]};
                if ({red,green,blue} !== expected ||
                    hsync !== !(x>=656 && x<752) || vsync !== 1'b1)
                    $fatal(1,"Nexys VGA line mismatch at pixel %0d",x);
                if (x < 640 && rgb565 != 16'h0843)
                    shaded=shaded+1;
            end
            if (shaded < 100)
                $fatal(1,"Nexys VGA line is missing the cube");
        end
    endtask

    initial begin #30000000; $fatal(1,"Nexys simulation timeout"); end
endmodule
