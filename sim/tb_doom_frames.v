`timescale 1ns/1ps
module tb_doom_frames;
    parameter SCALE = 0;
    parameter TRIANGLES = 0;
    localparam ADDRESS_BITS = 15 + 2*SCALE;
    localparam PIXELS = 19200 << (2*SCALE);
    reg clk = 0;
    always #5 clk = !clk;
    reg reset = 1, stream = 0, valid = 0;
    reg [7:0] data;
    wire [7:0] reply;
    wire reply_valid, busy;
    reg [ADDRESS_BITS-1:0] sample_address;
    reg [15:0] colors [0:255];
    reg [2047:0] directory, pathname;
    integer count, frame, command_file, expected_file, palette_file, byte_value, i, lo, hi;
    reg previous_bank;
    integer strip_commands = 0, raster_triangles = 0;
    wire [7:0] next_opcode = dut.doom_mode.textured.data;
    always @(posedge clk) begin
        if (dut.doom_mode.textured.pop && dut.doom_mode.textured.state == 0 &&
            (next_opcode == 8'h03 || next_opcode == 8'h04))
            strip_commands <= strip_commands + 1;
        if (stream && dut.raster.valid && dut.raster.ready)
            raster_triangles <= raster_triangles + 1;
    end

    gpu_top #(.BOOT_DEMO(0), .RENDER_SCALE(SCALE), .DOOM_ENABLE(1),
              .DOOM_TRIANGLES(TRIANGLES)) dut(
        .clk(clk), .reset(reset), .host_valid(1'b0), .host_write(1'b0),
        .host_address(12'd0), .host_wdata(32'd0), .busy(busy),
        .doom_active(stream), .doom_data(data), .doom_valid(valid), .doom_bad(1'b0),
        .doom_reply(reply), .doom_reply_valid(reply_valid));

    task vblank;
        begin
            // Aim the VGA counter at the last active line's final clock.
            @(negedge clk);
            force dut.scanout.x = 799;
            force dut.scanout.y = 479;
            force dut.scanout.prescale = 3;
            @(posedge clk);
            #1;
            release dut.scanout.x;
            release dut.scanout.y;
            release dut.scanout.prescale;
        end
    endtask

    task serial_byte;
        input [7:0] value;
        begin
            @(negedge clk);
            while (dut.doom_mode.textured.full) @(negedge clk);
            data = value;
            valid = 1;
            @(negedge clk);
            valid = 0;
        end
    endtask

    initial begin
        if (!$value$plusargs("dir=%s", directory) || !$value$plusargs("frames=%d", count))
            $fatal(1, "Supply +dir and +frames");
        repeat (3) @(negedge clk);
        reset = 0;
        wait(dut.state == 12); // wait for the original renderer's clear to finish
        vblank();
        @(negedge clk);
        stream = 1;
        wait(reply_valid);
        if (reply !== (SCALE == 0 ? 8'hb0 : 8'hb1))
            $fatal(1, "incorrect resolution reply");
        @(negedge clk);

        for (frame = 0; frame < count; frame = frame + 1) begin
            previous_bank = dut.front_bank;
            $sformat(pathname, "%0s/frame%04d.cmd", directory, frame);
            command_file = $fopen(pathname, "rb");
            if (command_file == 0) $fatal(1, "cannot read %0s", pathname);
            byte_value = $fgetc(command_file);
            while (byte_value != -1) begin
                serial_byte(byte_value[7:0]);
                if (dut.doom_mode.textured.failed) $fatal(1, "command stream fault in frame %0d", frame);
                byte_value = $fgetc(command_file);
            end
            $fclose(command_file);
            wait(dut.doom_mode.textured.present);
            repeat (4) @(negedge clk);
            if ($test$plusargs("expect_triangles") && raster_triangles != 2 * strip_commands)
                $fatal(1, "each textured strip must reach the shared rasterizer as two triangles: %0d strips, %0d triangles", strip_commands, raster_triangles);
            if (dut.front_bank !== previous_bank)
                $fatal(1, "bank switched before vblank");
            vblank();
            if (dut.front_bank !== !previous_bank || !dut.doom_display)
                $fatal(1, "vblank did not present the indexed frame");

            $sformat(pathname, "%0s/frame%04d.pal", directory, frame);
            palette_file = $fopen(pathname, "rb");
            if (palette_file == 0) $fatal(1, "cannot read %0s", pathname);
            for (i = 0; i < 256; i = i + 1) begin
                lo = $fgetc(palette_file);
                hi = $fgetc(palette_file);
                if (lo < 0 || hi < 0) $fatal(1, "premature palette EOF");
                colors[i] = {hi[7:0], lo[7:0]};
            end
            $fclose(palette_file);

            $sformat(pathname, "%0s/frame%04d.idx", directory, frame);
            expected_file = $fopen(pathname, "rb");
            if (expected_file == 0) $fatal(1, "cannot read %0s", pathname);
            force dut.display_address = sample_address;
            for (i = 0; i < PIXELS; i = i + 1) begin
                @(negedge clk);
                sample_address = i;
                byte_value = $fgetc(expected_file);
                if (byte_value < 0) $fatal(1, "premature framebuffer EOF");
                repeat (2) @(posedge clk);
                #1;
                if (dut.display_color !== {8'h00, byte_value[7:0]} || dut.doom_rgb !== colors[byte_value])
                    $fatal(1, "scale %0d frame %0d pixel %0d: index %h != %h or RGB %h != %h",
                           SCALE, frame, i, dut.display_color, byte_value[7:0],
                           dut.doom_rgb, colors[byte_value]);
            end
            release dut.display_address;
            $fclose(expected_file);
            $display("PASS scale %0d frame %0d: %0d palette indices and RGB565 colors", SCALE, frame, PIXELS);
        end
        if ($test$plusargs("expect_triangles") && strip_commands == 0)
            $fatal(1, "fixture did not exercise any textured strips");
        $display("Replay saw %0d textured strips and %0d shared raster triangles", strip_commands, raster_triangles);
        @(negedge clk);
        serial_byte(8'hff);
        wait (reply_valid);
        if (reply !== 8'he3) $fatal(1, "invalid opcode did not report stream error");
        $finish;
    end

    initial begin
        #150000000;
        $fatal(1, "frame replay timed out");
    end
endmodule
