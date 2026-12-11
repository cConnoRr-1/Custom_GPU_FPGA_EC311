`timescale 1ns/1ps
module render_buffer #(
    parameter RENDER_SCALE = 0
)(
    input wire clk, reset,
    input wire clear, fragment, front_bank,
    input wire [14+2*RENDER_SCALE:0] draw_address,
    input wire [15:0] draw_color, draw_depth,
    input wire [14+2*RENDER_SCALE:0] display_address,
    output wire [15:0] display_color,
    output wire fragment_pending
);
    localparam ADDRESS_BITS = 15 + 2*RENDER_SCALE;
    wire [15:0] old_depth;
    wire fragment_write;
    wire [ADDRESS_BITS-1:0] fragment_address;
    wire [15:0] fragment_color, fragment_depth;

    wire write_pixel = clear || (fragment_write && !reset);
    wire [ADDRESS_BITS-1:0] write_address = clear ? draw_address : fragment_address;
    wire [15:0] write_color = clear ? draw_color : fragment_color;
    wire [15:0] write_depth = clear ? 16'd0 : fragment_depth;
    wire [15:0] scan0, scan1;
    assign display_color = front_bank ? scan1 : scan0;

    // VGA scans the presented buffer while clear and draw target its peer.
    // The rasterizer spaces samples so the previous depth write retires
    // before another sample can read the same address.
    generate if (RENDER_SCALE == 0) begin : compact
        (* ram_style = "block" *) reg [15:0] colors [0:19199];
        (* ram_style = "block" *) reg [15:0] colors_alt [0:19199];
        (* ram_style = "block" *) reg [15:0] depths [0:19199];
        reg [15:0] color0_read, color1_read, depth_read;
        reg pending;
        reg [ADDRESS_BITS-1:0] address;
        reg [15:0] color, depth;
        assign fragment_pending = pending;
        assign fragment_write = pending && depth > old_depth;
        assign fragment_address = address;
        assign fragment_color = color;
        assign fragment_depth = depth;
        assign scan0 = color0_read;
        assign scan1 = color1_read;
        assign old_depth = depth_read;

        always @(posedge clk) begin
            if (!front_bank)
                color0_read <= colors[display_address];
            else if (write_pixel)
                colors[write_address] <= write_color;
        end

        always @(posedge clk) begin
            if (front_bank)
                color1_read <= colors_alt[display_address];
            else if (write_pixel)
                colors_alt[write_address] <= write_color;
        end

        always @(posedge clk) begin
            if (fragment)
                depth_read <= depths[draw_address];
            if (write_pixel)
                depths[write_address] <= write_depth;
        end
        always @(posedge clk) begin
            pending <= fragment && !reset;
            if (fragment) begin
                address <= draw_address;
                color <= draw_color;
                depth <= draw_depth;
            end
        end
    end else begin : banked
        reg pending_read, pending_compare, commit;
        reg [ADDRESS_BITS-1:0] read_address, compare_address, commit_address;
        reg [15:0] read_color, read_depth, compare_color, compare_depth;
        reg [15:0] commit_color, commit_depth;
        assign fragment_pending = pending_read || pending_compare || commit;
        assign fragment_write = commit;
        assign fragment_address = commit_address;
        assign fragment_color = commit_color;
        assign fragment_depth = commit_depth;

        frame_ram_320 color0(clk, !front_bank, display_address, scan0,
            write_pixel && front_bank, write_address, write_color);
        frame_ram_320 color1(clk, front_bank, display_address, scan1,
            write_pixel && !front_bank, write_address, write_color);
        frame_ram_320 #(.PIPELINED_READ(1)) z_buffer(clk, fragment, draw_address,
            old_depth, write_pixel, write_address, write_depth);

        // The RAM read, grouped read selection, depth test, and write
        // occupy four edges. Keep addresses and pixel data with the test.
        always @(posedge clk) begin
            if (reset) begin
                pending_read <= 0;
                pending_compare <= 0;
                commit <= 0;
            end else begin
                pending_read <= fragment;
                pending_compare <= pending_read;
                commit <= pending_compare && compare_depth > old_depth;
                if (fragment) begin
                    read_address <= draw_address;
                    read_color <= draw_color;
                    read_depth <= draw_depth;
                end
                if (pending_read) begin
                    compare_address <= read_address;
                    compare_color <= read_color;
                    compare_depth <= read_depth;
                end
                if (pending_compare) begin
                    commit_address <= compare_address;
                    commit_color <= compare_color;
                    commit_depth <= compare_depth;
                end
            end
        end
    end endgenerate
endmodule

module frame_ram_320 #(
    parameter PIPELINED_READ = 0
)(
    input wire clk, read_enable,
    input wire [16:0] read_address,
    output wire [15:0] read_data,
    input wire write_enable,
    input wire [16:0] write_address,
    input wire [15:0] write_data
);
    localparam PAGE_COUNT = 38; // 37 x 2,048 plus 1 x 1,024 = 76,800 words.
    wire [15:0] page_data [0:PAGE_COUNT-1];
    wire [PAGE_COUNT-1:0] selected;

    // Decode the page in the same cycle as the synchronous RAM reads.
    // Combine their registered outputs in fabric with a one-hot select.
    genvar page;
    generate for (page=0; page<PAGE_COUNT; page=page+1) begin : page_bank
        localparam [5:0] PAGE = page;
        localparam WORD_BITS = page == PAGE_COUNT-1 ? 10 : 11;
        wire page_read = read_address[16:11] == PAGE;
        wire page_write = write_address[16:11] == PAGE;
        reg latched_select;
        always @(posedge clk)
            if (read_enable)
                latched_select <= page_read;
        assign selected[page] = latched_select;

        frame_ram_page #(.WORD_BITS(WORD_BITS)) storage(
            clk, read_enable && page_read, read_address[WORD_BITS-1:0], page_data[page],
            write_enable && page_write, write_address[WORD_BITS-1:0], write_data
        );
    end endgenerate

    localparam BANKS_PER_GROUP = 8;
    localparam GROUP_COUNT = (PAGE_COUNT+BANKS_PER_GROUP-1)/BANKS_PER_GROUP;
    wire [PAGE_COUNT-1:0] gated_bits [0:15];
    genvar bit_index, bank;
    generate for (bit_index=0; bit_index<16; bit_index=bit_index+1) begin : bit_mux
        for (bank=0; bank<PAGE_COUNT; bank=bank+1) begin : gate
            assign gated_bits[bit_index][bank] = page_data[bank][bit_index] & selected[bank];
        end
        if (!PIPELINED_READ) begin : immediate
            assign read_data[bit_index] = |gated_bits[bit_index];
        end
    end endgenerate

    // The depth read combines neighboring pages before its middle register.
    // Scanout keeps its existing single-cycle read latency.
    genvar group_index, data_bit;
    generate if (PIPELINED_READ) begin : grouped
        reg read_issued;
        wire [GROUP_COUNT-1:0] group_bits [0:15];
        always @(posedge clk)
            read_issued <= read_enable;
        for (group_index=0; group_index<GROUP_COUNT; group_index=group_index+1) begin : partial
            localparam FIRST = group_index*BANKS_PER_GROUP;
            localparam COUNT = PAGE_COUNT-FIRST < BANKS_PER_GROUP ? PAGE_COUNT-FIRST : BANKS_PER_GROUP;
            wire [15:0] selected_data;
            reg [15:0] data;
            for (data_bit=0; data_bit<16; data_bit=data_bit+1) begin : partial_bit
                assign selected_data[data_bit] = |gated_bits[data_bit][FIRST +: COUNT];
                assign group_bits[data_bit][group_index] = data[data_bit];
            end
            always @(posedge clk)
                if (read_issued)
                    data <= selected_data;
        end
        for (data_bit=0; data_bit<16; data_bit=data_bit+1) begin : result_bit
            assign read_data[data_bit] = |group_bits[data_bit];
        end
    end endgenerate
endmodule

// Each instance fits one Artix-7 block RAM. The retained hierarchy keeps
// Vivado from inferring a single deep RAM that uses the dedicated cascade.
(* keep_hierarchy = "yes" *)
module frame_ram_page #(
    parameter WORD_BITS = 11
)(
    input wire clk, read_enable,
    input wire [WORD_BITS-1:0] read_address,
    output reg [15:0] read_data,
    input wire write_enable,
    input wire [WORD_BITS-1:0] write_address,
    input wire [15:0] write_data
);
    (* ram_style = "block" *) reg [15:0] words [0:(1<<WORD_BITS)-1];

    always @(posedge clk)
        if (read_enable)
            read_data <= words[read_address];

    always @(posedge clk)
        if (write_enable)
            words[write_address] <= write_data;
endmodule
