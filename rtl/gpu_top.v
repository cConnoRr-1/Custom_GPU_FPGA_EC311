`timescale 1ns/1ps
module gpu_top #(
    parameter BOOT_DEMO = 1,
    parameter PIXEL_DIV = 4,
    parameter PROGRAM_FILE = "demo/cube_shader.hex",
    parameter VERTEX_FILE = "demo/cube_vertices.hex",
    parameter RECIP_FILE = "demo/recip.hex",
    parameter RENDER_SCALE = 0,
    parameter DOOM_ENABLE = 0,
    parameter DOOM_TRIANGLES = 0,
    parameter CLOCK_HZ = 100000000,
    parameter FPS_OVERLAY = 0
)(
    input wire clk, reset,
    input wire host_valid, host_write,
    input wire [11:0] host_address,
    input wire [31:0] host_wdata,
    output wire host_ready,
    output wire [31:0] host_rdata,
    output wire busy, fault, initialized,
    output wire hsync, vsync,
    output wire [4:0] red,
    output wire [5:0] green,
    output wire [4:0] blue,
    input wire doom_active,
    input wire [7:0] doom_data,
    input wire doom_valid, doom_bad,
    output wire [7:0] doom_reply,
    output wire doom_reply_valid
);
    localparam CLEAR=0, IDLE=1, GATHER=2, INIT=3, FETCH=4, EXEC=5, EXPORT=6, DRAIN=7,
               MUL_PARTS=8, MUL_COMBINE=9, ALU_RESULT=10, ALU_COMMIT=11, PRESENT=12;
    localparam ADDRESS_BITS = 15 + 2*RENDER_SCALE;
    localparam FRAME_PIXELS = 19200 << (2*RENDER_SCALE);
    reg [3:0] state;
    reg [31:0] program_mem [0:255];
    reg [31:0] vertex_mem [0:1023];
    initial begin
        if (BOOT_DEMO) begin
            $readmemh(PROGRAM_FILE, program_mem);
            $readmemh(VERTEX_FILE, vertex_mem);
        end
    end

    reg [255:0] uniforms;
    reg [8:0] count, base, pc;
    reg [2:0] active_lanes;
    reg [1:0] export_lane;
    wire [2:0] next_lane = {1'b0, export_lane} + 3'd1;
    reg [4:0] gather_step;
    reg [31:0] vertex_word, instruction;
    reg [511:0] batch;
    reg [ADDRESS_BITS-1:0] clear_address;
    reg [15:0] background;
    reg draw_after_clear, has_frame, error_flag, exported, front_bank;
    wire vblank_start;
    wire [8:0] remaining = count - base;
    // Each two-bit base-4 digit has weight 1 modulo 3.
    wire [3:0] count_digits = {2'b0, count[1:0]} + {2'b0, count[3:2]} +
                              {2'b0, count[5:4]} + {2'b0, count[7:6]} +
                              {3'b0, count[8]};
    wire valid_count = count != 0 &&
                       (count_digits == 3 || count_digits == 6 ||
                        count_digits == 9 || count_digits == 12);
    wire [9:0] vertex_address = {base[7:0], 2'b00} + {6'b0, gather_step[3:0]};
    wire [5:0] opcode = instruction[31:26];
    wire triangle_valid, raster_ready, vertex_ready, fragment, fragment_pending;
    wire [111:0] lanes [0:3];
    wire [111:0] t0, t1, t2;
    wire [ADDRESS_BITS-1:0] fragment_address, display_address;
    wire [15:0] fragment_depth, fragment_color, display_color;
    wire host_transfer = host_valid && host_ready && host_write;

    wire doom_write, doom_presented, doom_display;
    wire [ADDRESS_BITS-1:0] doom_address;
    wire [7:0] doom_index;
    wire [15:0] doom_rgb;
    wire doom_uses_raster, doom_triangle_valid, doom_fragment_ready, raster_fragment;
    wire [111:0] doom_v0, doom_v1, doom_v2;

    generate if (DOOM_ENABLE) begin : doom_mode
        reg started, indexed_frame, reported_fault;
        wire present, failed, pixel_write;
        wire [ADDRESS_BITS-1:0] pixel_address;
        wire [7:0] pixel_index;
        reg write_pending;
        reg [ADDRESS_BITS-1:0] write_address;
        reg [7:0] write_index;
        wire start = doom_active && !started && state == IDLE;
        wire report_fault = failed && !reported_fault;
        assign doom_write = write_pending;
        assign doom_address = write_address;
        assign doom_index = write_index;
        // The back bank must receive the last registered write before the swap.
        assign doom_presented = present && !write_pending && vblank_start;
        assign doom_display = indexed_frame;
        assign doom_reply = report_fault ? 8'he3 : start ?
                            (RENDER_SCALE == 0 ? 8'hb0 : 8'hb1) : 8'hb2;
        assign doom_reply_valid = start || doom_presented || report_fault;
        assign doom_uses_raster = DOOM_TRIANGLES && started;
        doom_draw #(.RENDER_SCALE(RENDER_SCALE), .USE_TRIANGLES(DOOM_TRIANGLES)) textured(
            .clk(clk), .reset(reset), .enabled(started), .front_bank(front_bank),
            .serial_byte(doom_data), .serial_valid(doom_valid), .serial_error(doom_bad),
            .failed(failed), .present(present), .presented(doom_presented),
            .pixel_write(pixel_write), .pixel_address(pixel_address), .pixel_index(pixel_index),
            .scan_index(display_color[7:0]), .scan_rgb(doom_rgb),
            .triangle_valid(doom_triangle_valid), .triangle_ready(raster_ready),
            .triangle_v0(doom_v0), .triangle_v1(doom_v1), .triangle_v2(doom_v2),
            .fragment_valid(raster_fragment), .fragment_ready(doom_fragment_ready),
            .fragment_address(fragment_address));
        always @(posedge clk) begin
            if (reset) begin
                started <= 0;
                indexed_frame <= 0;
                reported_fault <= 0;
                write_pending <= 0;
            end else begin
                // Separate the FIFO/draw decode from the framebuffer page decode.
                write_pending <= pixel_write;
                if (pixel_write) begin
                    write_address <= pixel_address;
                    write_index <= pixel_index;
                end
                if (start) started <= 1;
                if (doom_presented) indexed_frame <= 1;
                if (report_fault) reported_fault <= 1;
            end
        end
    end else begin : triangle_only
        assign doom_write = 0;
        assign doom_presented = 0;
        assign doom_display = 0;
        assign doom_address = 0;
        assign doom_index = 0;
        assign doom_rgb = 0;
        assign doom_reply = 0;
        assign doom_reply_valid = 0;
        assign doom_uses_raster = 0;
        assign doom_triangle_valid = 0;
        assign doom_fragment_ready = 0;
        assign doom_v0 = 0;
        assign doom_v1 = 0;
        assign doom_v2 = 0;
    end endgenerate

    assign busy = state != IDLE;
    assign fault = error_flag;
    assign initialized = has_frame;
    assign host_ready = (state == IDLE && host_write) || !host_write;
    assign host_rdata = host_address == 12'hf03 ? {29'b0, has_frame, error_flag, busy} : 32'd0;

    genvar g;
    generate for (g=0; g<4; g=g+1) begin : simd
        simd_lane #(.RECIP_FILE(RECIP_FILE)) lane(
            .clk(clk), .init(state == INIT), .read_operands(state == EXEC),
            .multiply_parts(state == MUL_PARTS), .combine_parts(state == MUL_COMBINE),
            .calculate(state == ALU_RESULT), .commit(state == ALU_COMMIT),
            .instruction(instruction), .vertex(batch[g*128 +: 128]),
            .uniforms(uniforms), .vertex_out(lanes[g])
        );
    end endgenerate

    primitive_assembly primitives(clk, reset, state == CLEAR || state == IDLE,
        state == EXPORT, vertex_ready, lanes[export_lane], triangle_valid,
        raster_ready && !doom_uses_raster, t0, t1, t2);
    rasterizer #(.RENDER_SCALE(RENDER_SCALE)) raster(
        .clk(clk), .reset(reset), .ready(raster_ready),
        .valid(doom_uses_raster ? doom_triangle_valid : triangle_valid),
        .v0(doom_uses_raster ? doom_v0 : t0),
        .v1(doom_uses_raster ? doom_v1 : t1),
        .v2(doom_uses_raster ? doom_v2 : t2),
        .fragment(raster_fragment), .address(fragment_address),
        .color(fragment_color), .depth(fragment_depth),
        .ordered_strip(doom_uses_raster), .fragment_ready(doom_fragment_ready));
    assign fragment = raster_fragment && !doom_uses_raster;
    render_buffer #(.RENDER_SCALE(RENDER_SCALE)) buffers(clk, reset, (state == CLEAR || doom_write) && !reset,
        fragment, front_bank, doom_write ? doom_address :
        (state == CLEAR ? clear_address : fragment_address),
        doom_write ? {8'd0, doom_index} : (state == CLEAR ? background : fragment_color),
        fragment_depth, display_address, display_color, fragment_pending);
    // Count the same events that flip the displayed color bank.
    wire frame_presented = (state == PRESENT && vblank_start) ||
                           (state == IDLE && doom_presented);
    vga_scanout #(.PIXEL_DIV(PIXEL_DIV), .RENDER_SCALE(RENDER_SCALE),
                  .CLOCK_HZ(CLOCK_HZ), .FPS_OVERLAY(FPS_OVERLAY)) scanout(
        .clk(clk), .reset(reset), .initialized(has_frame), .address(display_address),
        .color(doom_display ? doom_rgb : display_color), .hsync(hsync), .vsync(vsync),
        .red(red), .green(green), .blue(blue), .vblank_start(vblank_start),
        .frame_presented(frame_presented));

    always @(posedge clk) begin
        if (!reset && host_transfer && host_address[11:8] == 4'h0)
            program_mem[host_address[7:0]] <= host_wdata;
        if (!reset && host_transfer && host_address[11:10] == 2'b01)
            vertex_mem[host_address[9:0]] <= host_wdata;
        if (state == FETCH)
            instruction <= program_mem[pc[7:0]];
        if (state == GATHER && gather_step < {active_lanes, 2'b00})
            vertex_word <= vertex_mem[vertex_address];
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= CLEAR;
            clear_address <= 0;
            background <= 16'h0843;
            count <= BOOT_DEMO ? 9'd36 : 9'd0;
            uniforms <= 0;
            has_frame <= 0;
            front_bank <= 0;
            error_flag <= 0;
            draw_after_clear <= BOOT_DEMO != 0;
        end else case (state)
            CLEAR: begin
                if (clear_address == FRAME_PIXELS-1) begin
                    base <= 0;
                    active_lanes <= count >= 4 ? 3'd4 : count[2:0];
                    gather_step <= 0;
                    state <= draw_after_clear ? GATHER : PRESENT;
                end else
                    clear_address <= clear_address + 1'b1;
            end
            IDLE: if (doom_presented) begin
                front_bank <= !front_bank;
                has_frame <= 1;
            end else if (host_transfer) begin
                if (host_address[11:3] == 9'h100)
                    uniforms[host_address[2:0]*32 +: 32] <= host_wdata;
                case (host_address)
                    12'hf00: count <= host_wdata <= 256 ? host_wdata[8:0] : 9'd0;
                    12'hf02: background <= host_wdata[15:0];
                    12'hf01: begin
                        if (host_wdata == 2 ||
                            (host_wdata == 1 && valid_count)) begin
                            error_flag <= 0;
                            draw_after_clear <= host_wdata == 1;
                            clear_address <= 0;
                            state <= CLEAR;
                        end else
                            error_flag <= 1;
                    end
                    default: ;
                endcase
            end
            GATHER: begin
                if (gather_step != 0)
                    batch[(gather_step-5'd1)*32 +: 32] <= vertex_word;
                if (gather_step == {active_lanes, 2'b00})
                    state <= INIT;
                else
                    gather_step <= gather_step + 1'b1;
            end
            INIT: begin
                pc <= 0;
                exported <= 0;
                state <= FETCH;
            end
            FETCH: state <= EXEC;
            EXEC: begin
                pc <= pc + 1'b1;
                case (opcode)
                    6'h0e: begin
                        if (exported) begin
                            error_flag <= 1;
                            state <= DRAIN;
                        end else begin
                            exported <= 1;
                            export_lane <= 0;
                            state <= EXPORT;
                        end
                    end
                    6'h3f: begin
                        if (!exported) begin
                            error_flag <= 1;
                            state <= DRAIN;
                        end else if (remaining <= 4)
                            state <= DRAIN;
                        else begin
                            base <= base + 9'd4;
                            active_lanes <= remaining >= 8 ? 3'd4 : remaining[2:0] - 3'd4;
                            gather_step <= 0;
                            state <= GATHER;
                        end
                    end
                    default: begin
                        if (opcode <= 6'h0c && pc < 255)
                            state <= opcode == 0 ? FETCH :
                                     (opcode == 3 || opcode == 4) ? MUL_PARTS : ALU_RESULT;
                        else begin
                            error_flag <= 1;
                            state <= DRAIN;
                        end
                    end
                endcase
            end
            MUL_PARTS: state <= MUL_COMBINE;
            MUL_COMBINE: state <= ALU_RESULT;
            ALU_RESULT: state <= ALU_COMMIT;
            ALU_COMMIT: state <= FETCH;
            EXPORT: if (vertex_ready) begin
                if (next_lane == active_lanes) begin
                    if (pc == 256) begin
                        error_flag <= 1;
                        state <= DRAIN;
                    end else
                        state <= FETCH;
                end else
                    export_lane <= export_lane + 1'b1;
            end
            DRAIN: if (raster_ready && !triangle_valid && !fragment_pending)
                state <= error_flag ? IDLE : PRESENT;
            PRESENT: if (vblank_start) begin
                front_bank <= !front_bank;
                has_frame <= 1;
                state <= IDLE;
            end
            default: state <= IDLE;
        endcase
    end
endmodule
