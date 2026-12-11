`timescale 1ns/1ps
module tb_nexys_a7_50mhz;
    reg clk=0, reset_n=1, uart_rx=1;
    always #5 clk=~clk;
    wire uart_tx, hsync, vsync;
    wire [3:0] red, green, blue;
    gpu_nexys_a7_50mhz dut(clk,reset_n,uart_rx,uart_tx,hsync,vsync,red,green,blue);

    localparam UART_BIT_NS=8680;
    task send_byte;
        input [7:0] value;
        integer bit_index;
        begin
            uart_rx=0;
            #UART_BIT_NS;
            for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
                uart_rx=value[bit_index];
                #UART_BIT_NS;
            end
            uart_rx=1;
            #UART_BIT_NS;
        end
    endtask

    task receive_byte;
        input [7:0] expected;
        integer bit_index;
        reg [7:0] observed;
        begin
            @(negedge uart_tx);
            #(UART_BIT_NS/2);
            if (uart_tx !== 1'b0) $fatal(1,"UART start bit");
            for(bit_index=0;bit_index<8;bit_index=bit_index+1) begin
                #UART_BIT_NS;
                observed[bit_index]=uart_tx;
            end
            #UART_BIT_NS;
            if (uart_tx !== 1'b1 || observed !== expected)
                $fatal(1,"UART response byte %h expected %h",observed,expected);
        end
    endtask

    integer x, shaded;
    reg [15:0] rgb565;
    time pixel_start;
    initial begin
        @(negedge clk); reset_n=0;
        repeat(4) @(negedge clk);
        reset_n=1;
        wait (dut.pll_locked === 1'b1);
        wait (dut.video.board.gpu.initialized && !dut.video.board.gpu.busy);
        if (dut.video.board.gpu.fault)
            $fatal(1,"Nexys 50 MHz demo reported a fault");
        fork
            begin
                send_byte(8'ha5); send_byte(8'h03); send_byte(8'h0f);
                repeat(4) send_byte(0);
            end
            begin
                receive_byte(8'h5a); receive_byte(8'h04);
                repeat(3) receive_byte(0);
            end
        join
        wait (dut.video.board.gpu.scanout.x == 0 &&
              dut.video.board.gpu.scanout.y == 240 && dut.video.board.gpu.scanout.prescale == 0);
        pixel_start=$time;
        shaded=0;
        for (x=0; x<800; x=x+1) begin
            repeat(2) @(posedge dut.gpu_clk);
            #1;
            rgb565 = x < 640 ? (dut.video.board.gpu.front_bank ? dut.video.board.gpu.buffers.compact.colors_alt[60*160 + x/4] : dut.video.board.gpu.buffers.compact.colors[60*160 + x/4]) : 16'd0;
            if ({red,green,blue} !== {rgb565[15:12],rgb565[10:7],rgb565[4:1]} ||
                hsync !== !(x>=656 && x<752) || vsync !== 1'b1)
                $fatal(1,"VGA line mismatch at pixel %0d",x);
            if (x < 640 && rgb565 != 16'h0843)
                shaded=shaded+1;
        end
        if (shaded < 100 || $time - pixel_start != 32001)
            $fatal(1,"VGA line content or pixel period");
        $display("PASS Nexys 50 MHz (boot cube, 25 MHz VGA and 115200-baud host read)");
        $finish;
    end

    initial begin #30000000; $fatal(1,"Nexys 50 MHz simulation timeout"); end
endmodule
