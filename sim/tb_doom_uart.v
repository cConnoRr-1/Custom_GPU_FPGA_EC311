`timescale 1ns/1ps
module tb_doom_uart;
    parameter SCALE = 0;
    parameter DIVISOR = 17;
    parameter TRIANGLES = 0;
    localparam [15:0] WIDTH = 160 << SCALE;
    localparam real PC_BIT_NS = DIVISOR == 17 ? 166.667 : 500.0;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset_n = 0, rx = 1;
    wire tx;
    wire [3:0] red, green, blue;
    integer i;
    reg [7:0] reply;
    reg bank_before;

    gpu_nexys_a7 #(.BOOT_DEMO(0), .DOOM_ENABLE(1), .RENDER_SCALE(SCALE),
                  .CLKS_PER_BIT(DIVISOR), .DOOM_TRIANGLES(TRIANGLES)) dut(
        .clk(clk), .reset_n(reset_n), .uart_rx(rx), .uart_tx(tx),
        .red(red), .green(green), .blue(blue));

    task send;
        input [7:0] value;
        integer bit_index;
        begin
            rx = 0;
            #(PC_BIT_NS);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                rx = value[bit_index];
                #(PC_BIT_NS);
            end
            rx = 1;
            #(PC_BIT_NS);
        end
    endtask

    task upload_byte;
        input [15:0] address;
        input [7:0] value;
        begin
            send(8'h01);
            send(address[7:0]); send(address[15:8]);
            send(8'h01); send(8'h00);
            send(value);
        end
    endtask

    task span;
        input [23:0] address;
        input [15:0] count;
        integer n;
        begin
            send(8'h04);
            send(address[7:0]); send(address[15:8]); send(address[23:16]);
            send(count[7:0]); send(count[15:8]);
            send(8'h00); send(8'h60); // Flat base 0x6000.
            send(8'he0);             // Use light page 0xe0.
            for (n = 0; n < 8; n = n + 1) send(8'h00); // Fixed sample and zero step.
        end
    endtask

    task receive;
        output [7:0] value;
        integer bit_index;
        begin
            @(negedge tx);
            #(PC_BIT_NS * 1.5);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                value[bit_index] = tx;
                #(PC_BIT_NS);
            end
            if (!tx) $fatal(1, "invalid stop bit");
        end
    endtask

    task vblank;
        begin
            @(negedge clk);
            force dut.board.gpu.scanout.x = 799;
            force dut.board.gpu.scanout.y = 479;
            force dut.board.gpu.scanout.prescale = 3;
            @(posedge clk);
            #1;
            release dut.board.gpu.scanout.x;
            release dut.board.gpu.scanout.y;
            release dut.board.gpu.scanout.prescale;
        end
    endtask

    initial begin
        repeat (5) @(negedge clk);
        reset_n = 1;
        wait(dut.board.gpu.state == 12);
        vblank();
        fork
            send(8'hd0);
            receive(reply);
        join
        if (reply !== (SCALE == 0 ? 8'hb0 : 8'hb1))
            $fatal(1, "expected Doom handshake, got %h", reply);

        repeat (30) @(negedge clk);
        send(8'h02);             // palette entry 7 is red
        for (i = 0; i < 512; i = i + 1) begin
            if (i == 15) send(8'hf8);
            else send(8'h00);
        end
        send(8'h05);             // literal writing index 7 to pixel zero
        send(8'h00); send(8'h00); send(8'h00);
        send(8'h01); send(8'h00); send(8'h07);
        if (TRIANGLES) begin
            upload_byte(16'h6000, 8'h19);
            upload_byte(16'he019, 8'h07);
            // Stress continuous 6-Mbaud traffic with the longest possible spans.
            for (i = 0; i < 32; i = i + 1) span(WIDTH, WIDTH);
        end
        bank_before = dut.board.gpu.front_bank;
        send(8'h06);
        wait(dut.board.gpu.doom_mode.textured.present);
        if (dut.board.gpu.front_bank !== bank_before)
            $fatal(1, "early frame swap");
        fork
            vblank();
            receive(reply);
        join
        if (reply !== 8'hb2 || dut.board.gpu.front_bank !== !bank_before)
            $fatal(1, "frame did not present after vblank");
        // The initial clear and the Doom PRESENT each flip the bank once.
        if (dut.board.gpu.scanout.overlay.hud.frame_count !== 8'h02)
            $fatal(1, "FPS counter did not count both frame presentations");

        @(negedge clk);
        force dut.board.gpu.scanout.x = 0;
        force dut.board.gpu.scanout.y = 0;
        repeat (8) @(negedge clk);
        if ({red, green, blue} !== 12'hf00)
            $fatal(1, "physical VGA port expected red, got %h", {red, green, blue});
        release dut.board.gpu.scanout.x;
        release dut.board.gpu.scanout.y;
        if (TRIANGLES) begin
            force dut.board.gpu.scanout.x = 639;
            force dut.board.gpu.scanout.y = SCALE == 0 ? 4 : 2;
            repeat (8) @(negedge clk);
            if ({red, green, blue} !== 12'hf00)
                $fatal(1, "last pixel of textured span missing from VGA output");
            release dut.board.gpu.scanout.x;
            release dut.board.gpu.scanout.y;
        end
        // The text is composited onto the VGA pins after game color lookup.
        @(negedge clk);
        force dut.board.gpu.scanout.x = 0;
        force dut.board.gpu.scanout.y = 12;
        repeat (2) @(negedge clk);
        force dut.board.gpu.scanout.x = 530;
        repeat (5) @(negedge clk);
        if ({red, green, blue} !== 12'hfff)
            $fatal(1, "FPS glyph did not reach the physical VGA outputs");
        force dut.board.gpu.scanout.x = 528;
        repeat (5) @(negedge clk);
        if ({red, green, blue} !== 12'h000)
            $fatal(1, "FPS label background did not reach the physical VGA outputs");
        release dut.board.gpu.scanout.x;
        release dut.board.gpu.scanout.y;

        repeat (20) @(negedge clk);
        fork
            if (TRIANGLES)
                span(WIDTH-1, 2); // Invalid: a span crosses into the next row.
            else
                send(8'hff);
            receive(reply);
        join
        if (reply !== 8'he3)
            $fatal(1, "stream error did not report");
        $display("PASS Doom serial (scale %0d, UART divider %0d, triangles %0d, bank swap, RGB DAC, stream fault)", SCALE, DIVISOR, TRIANGLES);
        $finish;
    end

    initial begin
        #20000000;
        $fatal(1, "Doom serial timed out");
    end
endmodule
