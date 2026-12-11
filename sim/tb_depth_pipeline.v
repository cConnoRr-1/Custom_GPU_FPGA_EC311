`timescale 1ns/1ps
module tb_depth_pipeline;
    reg clk=0, reset=1, clear=0, fragment=0, front_bank=0;
    always #5 clk=~clk;
    reg [16:0] draw_address=0, display_address=0;
    reg [15:0] draw_color=0, draw_depth=0;
    wire [15:0] display_color;
    wire fragment_pending;
    render_buffer #(.RENDER_SCALE(1)) dut(
        .clk(clk), .reset(reset), .clear(clear), .fragment(fragment),
        .front_bank(front_bank), .draw_address(draw_address), .draw_color(draw_color),
        .draw_depth(draw_depth), .display_address(display_address),
        .display_color(display_color), .fragment_pending(fragment_pending)
    );

    task clear_pixel;
        input [16:0] location;
        begin
            @(negedge clk);
            draw_address=location; draw_color=16'h0843; clear=1;
            @(negedge clk); clear=0;
        end
    endtask

    task draw_pixel;
        input [16:0] location;
        input [15:0] depth, color;
        input expect_commit;
        begin
            @(negedge clk);
            draw_address=location; draw_depth=depth; draw_color=color; fragment=1;
            @(posedge clk); #1;
            if (!fragment_pending) $fatal(1,"fragment missing from depth read stage");
            @(negedge clk); fragment=0;
            @(posedge clk); #1;
            if (!fragment_pending) $fatal(1,"fragment missing from depth comparison stage");
            @(posedge clk); #1;
            if (fragment_pending !== expect_commit) $fatal(1,"incorrect write-stage valid");
            @(posedge clk); #1;
            if (fragment_pending) $fatal(1,"write did not retire");
        end
    endtask

    task expect_color;
        input [16:0] location;
        input [15:0] expected;
        begin
            @(negedge clk); display_address=location;
            @(posedge clk); #1;
            if (display_color !== expected)
                $fatal(1,"at %0d expected %04x got %04x",location,expected,display_color);
        end
    endtask

    initial begin
        repeat(2) @(negedge clk); reset=0;
        clear_pixel(17'd2047);
        clear_pixel(17'd2048);
        clear_pixel(17'd76799);
        draw_pixel(17'd2047,16'd20000,16'hf800,1);
        draw_pixel(17'd2048,16'd44000,16'h07e0,1);
        draw_pixel(17'd2047,16'd14000,16'h001f,0);
        draw_pixel(17'd76799,16'd40000,16'hffff,1);
        draw_pixel(17'd2048,16'd44000,16'hffe0,0);
        draw_pixel(17'd2047,16'd28000,16'hf81f,1);
        @(negedge clk); front_bank=1;
        expect_color(17'd2047,16'hf81f);
        expect_color(17'd2048,16'h07e0);
        expect_color(17'd76799,16'hffff);
        $display("PASS high-res depth pipeline (bank boundary, write latency, nearer and equal fragments)");
        $finish;
    end
    initial begin #10000; $fatal(1,"depth pipeline timeout"); end
endmodule
