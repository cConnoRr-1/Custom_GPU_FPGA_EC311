`timescale 1ns/1ps
module tb_lane;
    reg clk=0, init=0;
    reg read_operands=0, multiply_parts=0, combine_parts=0, calculate=0, commit=0;
    always #5 clk=~clk;
    reg [31:0] instr;
    reg [127:0] vertex;
    wire [111:0] exported;
    simd_lane dut(
        .clk(clk), .init(init), .read_operands(read_operands), .multiply_parts(multiply_parts),
        .combine_parts(combine_parts), .calculate(calculate), .commit(commit),
        .instruction(instr), .vertex(vertex), .uniforms({224'd0,32'h11223344}),
        .vertex_out(exported)
    );

    task issue;
        input [31:0] word;
        input [4:0] target;
        input [31:0] expected;
        reg [31:0] previous;
        begin
            @(negedge clk);
            previous=dut.registers[target];
            instr=word;
            read_operands=1;
            @(negedge clk);
            read_operands=0;
            if (word[31:26] == 3 || word[31:26] == 4) begin
                multiply_parts=1;
                @(negedge clk);
                multiply_parts=0;
                combine_parts=1;
                @(negedge clk);
                combine_parts=0;
            end
            calculate=1;
            @(negedge clk);
            calculate=0;
            if (dut.registers[target] !== previous)
                $fatal(1,"register changed before writeback");
            commit=1;
            @(negedge clk);
            commit=0;
            if (dut.registers[target] !== expected)
                $fatal(1,"opcode word %h r%0d expected %h got %h",
                       word,target,expected,dut.registers[target]);
        end
    endtask

    task check_products;
        input signed [31:0] x,y;
        reg signed [63:0] expected;
        begin
            expected=x*y;
            vertex={64'b0,y,x};
            @(negedge clk); init=1;
            @(negedge clk); init=0;
            issue({6'd3,5'd5,5'd1,5'd2,11'd0},5,expected[31:0]);
            issue({6'd4,5'd5,5'd1,5'd2,11'd0},5,expected[47:16]);
            // A dependent op must see the newly committed result.
            issue({6'd1,5'd6,5'd5,5'd2,11'd0},6,expected[47:16]+y);
        end
    endtask

    integer test_num;
    initial begin
        vertex = {32'habcd,32'h00020000,32'h00008000,32'hfffe8000};
        @(negedge clk); init=1;
        @(negedge clk); init=0;
        if(dut.registers[24] !== 32'h11223344) $fatal(1,"uniform initialization");
        issue({6'd1,5'd20,5'd1,5'd2,11'd0},20,32'hffff0000);
        issue({6'd2,5'd21,5'd1,5'd2,11'd0},21,32'hfffe0000);
        issue({6'd4,5'd5,5'd1,5'd2,11'd0},5,32'hffff4000);
        issue({6'd3,5'd5,5'd1,5'd2,11'd0},5,32'h40000000);
        issue({6'd10,5'd13,5'd3,16'd0},13,32'h8000);
        if(exported !== {16'habcd,32'h8000,32'hfffe0000,32'hffff0000})
            $fatal(1,"export mapping");
        issue({6'd10,5'd5,5'd1,16'd0},5,0);
        issue({6'd6,5'd3,5'd0,16'd8},3,32'h00080000);
        issue({6'd10,5'd5,5'd3,16'd0},5,0);
        issue({6'd6,5'd3,5'd0,16'd1},3,32'h00010000);
        issue({6'd10,5'd5,5'd3,16'd0},5,32'h00010000);
        issue({6'd7,5'd3,5'd3,16'h0800},3,32'h00010800);
        issue({6'd10,5'd5,5'd3,16'd0},5,32'd63550);
        issue({6'd5,5'd6,5'd0,16'hffff},6,32'hffffffff);
        issue({6'd8,5'd7,5'd6,16'd31},7,32'hffffffff);
        issue({6'd9,5'd7,5'd6,16'd16},7,32'hffff0000);
        issue({6'd11,5'd8,5'd7,5'd3,11'd0},8,32'h00010000);
        issue({6'd12,5'd8,5'd8,5'd3,11'd0},8,32'h00000800);
        issue({6'd5,5'd0,5'd0,16'hffff},0,0);
        check_products(32'sh80000000,32'sh80000000);
        check_products(32'sh80000000,32'sh7fffffff);
        check_products(32'shffffffff,32'shffffffff);
        check_products(32'sh0000ffff,32'sh7fffffff);
        check_products(32'sh7fffffff,32'sh7fffffff);
        for(test_num=0;test_num<200;test_num=test_num+1)
            check_products($random,$random);
        $display("PASS SIMD lane (ALU, 205 signed product pairs, writeback, LUT and export)");
        $finish;
    end
endmodule
