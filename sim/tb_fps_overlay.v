`timescale 1ns/1ps
module tb_fps_overlay;
    reg clk = 0;
    always #5 clk = !clk;
    reg reset = 1, frame_presented = 0, vblank_start = 0;
    reg [9:0] x = 0, y = 0;
    wire active;
    wire [15:0] color;

    fps_overlay #(.CLOCK_HZ(16)) dut(
        .clk(clk), .reset(reset), .frame_presented(frame_presented),
        .vblank_start(vblank_start), .x(x), .y(y), .active(active), .color(color));

    task step;
        input presented, blank;
        begin
            @(negedge clk);
            frame_presented = presented;
            vblank_start = blank;
            @(posedge clk);
            #1;
        end
    endtask

    task pixel;
        input [9:0] px;
        input expected_active;
        input [15:0] expected_color;
        begin
            x = px;
            #1;
            if (active !== expected_active || (expected_active && color !== expected_color))
                $fatal(1, "Unexpected overlay pixel x=%0d y=%0d active=%b color=%h", x, y, active, color);
        end
    endtask

    initial begin
        repeat (2) @(posedge clk);
        #1 reset = 0;
        repeat (11) step(1, 0);
        repeat (4) step(0, 0);
        step(1, 0); // A frame on the final clock belongs to the ending window.
        if (dut.measured_fps !== 8'h12 || dut.visible_fps !== 8'h00)
            $fatal(1, "FPS measurement or visible update timing is wrong");
        step(0, 1);
        if (dut.visible_fps !== 8'h12)
            $fatal(1, "FPS digits did not update at blanking");
        y = 12;
        step(0, 0);  // x is zero, so the glyph row is prepared.
        pixel(527, 0, 16'h0000);
        pixel(529, 1, 16'h0000); // Left padding.
        pixel(530, 1, 16'hffff); // F, top row.
        pixel(594, 1, 16'h0000); // Digit 1, leftmost glyph column.
        pixel(598, 1, 16'hffff); // Digit 1, center glyph column.
        pixel(610, 1, 16'h0000); // Digit 2, leftmost glyph column.
        pixel(612, 1, 16'hffff); // Digit 2, second glyph column.
        pixel(613, 1, 16'hffff); // 2x horizontal pixel scale.
        pixel(632, 0, 16'h0000);
        repeat (14) step(0, 0);
        if (dut.measured_fps !== 8'h00 || dut.visible_fps !== 8'h12)
            $fatal(1, "A held frame must count zero and visible digits must stay stable");
        step(0, 1);
        if (dut.visible_fps !== 8'h00)
            $fatal(1, "Idle FPS was not shown at blanking");
        $display("PASS FPS overlay (12 presented frames, exact window, vblank latch, glyphs, idle zero)");
        $finish;
    end
endmodule
