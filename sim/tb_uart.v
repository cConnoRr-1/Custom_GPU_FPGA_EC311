`timescale 1ns/1ps
module tb_uart;
    localparam BIT_TICKS=16;
    reg clk=0, reset=1, rx=1, ready=1;
    always #5 clk=~clk;
    wire tx, valid, write;
    wire [11:0] address;
    wire [31:0] data;
    uart_host #(.CLKS_PER_BIT(BIT_TICKS)) dut(clk,reset,rx,tx,valid,write,address,
                                              data,ready,32'h654321fe,
                                              , , , , 8'd0, 1'b0);
    task send_byte;
        input [7:0] value;
        integer i;
        begin
            rx=0; repeat (BIT_TICKS) @(negedge clk);
            for(i=0;i<8;i=i+1) begin
                rx=value[i]; repeat(BIT_TICKS) @(negedge clk);
            end
            rx=1; repeat(BIT_TICKS) @(negedge clk);
        end
    endtask
    task receive_byte;
        input [7:0] expected;
        integer i;
        reg [7:0] value;
        begin
            @(negedge tx);
            repeat(BIT_TICKS/2) @(negedge clk);
            if(tx !== 0) $fatal(1,"UART start");
            for(i=0;i<8;i=i+1) begin
                repeat(BIT_TICKS) @(negedge clk);
                value[i]=tx;
            end
            repeat(BIT_TICKS) @(negedge clk);
            if(tx !== 1 || value !== expected)
                $fatal(1,"UART reply got %h, expected %h",value,expected);
        end
    endtask
    task packet;
        input [7:0] hi;
        begin
            send_byte(8'ha5); send_byte(8'h03); send_byte(hi);
            send_byte(8'h78); send_byte(8'h56); send_byte(8'h34); send_byte(8'h12);
        end
    endtask
    task response;
        input [7:0] tag;
        input [31:0] value;
        begin
            receive_byte(tag);
            receive_byte(value[7:0]); receive_byte(value[15:8]);
            receive_byte(value[23:16]); receive_byte(value[31:24]);
            repeat(BIT_TICKS) @(negedge clk);
        end
    endtask

    integer received=0;
    always @(posedge clk) if(valid) begin
        if(address !== 12'hf03 || data !== 32'h12345678 ||
           write !== (received != 1))
            $fatal(1,"UART bus packet %h %h %b",address,data,write);
        received=received+1;
    end

    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        send_byte(8'ha5);
        repeat(40*BIT_TICKS) @(negedge clk);
        fork packet(8'h8f); response(8'h5a,0); join
        fork packet(8'h0f); response(8'h5a,32'h654321fe); join
        ready=0;
        fork packet(8'h8f); response(8'he1,0); join
        if(received!=3) $fatal(1,"UART packet count");
        $display("PASS UART (write/read/busy, partial-packet timeout)");
        $finish;
    end
    initial begin #1000000; $fatal(1,"UART simulation timeout"); end
endmodule
