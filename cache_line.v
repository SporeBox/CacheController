`timescale 1ns / 1ps
module cache_line #(
    parameter ADDRESS_WORD_SIZE = 32,
    parameter TAG_SIZE = 19,
    parameter WORD_SIZE = 8
)(
    input clk,
    input rst_b,
    input [ADDRESS_WORD_SIZE-1:0] addr,
    input try_read,
    input try_write,
    input cache_write,
    input [1:0] line_id,
    input hit_miss_global,
    input [1:0] hit_index_global,
    input [1:0] victim_index_global,
    input [511:0] ram_block_in,
    input [WORD_SIZE-1:0] write_data,
    output [WORD_SIZE-1:0] data_out,
    output [511:0] full_block_out,
    output hit,
    output valid,
    output dirty
);

    // Address breakdown
    wire [TAG_SIZE-1:0] addr_tag;
    wire [5:0]          byte_offset;
    assign addr_tag    = addr[ADDRESS_WORD_SIZE-1 : ADDRESS_WORD_SIZE-TAG_SIZE];
    assign byte_offset = addr[5:0];

    // Selectie linie
    wire piesa_selectata   = hit_miss_global ? (hit_index_global == line_id)
                                             : (victim_index_global == line_id);
    wire actual_cache_write = cache_write && piesa_selectata;

    // ---------- TAG Register (structural) ----------
    wire [TAG_SIZE-1:0] tag_out;
    genvar i;
    generate
        for (i = 0; i < TAG_SIZE; i = i + 1) begin : tag_reg
            dff tag_dff (
                .clk(clk), .rst_b(rst_b),
                .en(actual_cache_write),
                .d(addr_tag[i]), .q(tag_out[i])
            );
        end
    endgenerate

    // ---------- Valid (wire intern) ----------
    wire valid_int;
    dff valid_dff (
        .clk(clk), .rst_b(rst_b),
        .en(actual_cache_write),
        .d(1'b1), .q(valid_int)
    );
    assign valid = valid_int;

    // ---------- HIT (declarat imediat după valid_int) ----------
    wire tag_match;
    comparator #(.N(TAG_SIZE)) tag_cmp (
        .a(tag_out), .b(addr_tag), .eq(tag_match)
    );
    wire hit_internal = tag_match && valid_int;
    assign hit = hit_internal;

    // ---------- Dirty ----------
    wire dirty_int;
    wire dirty_set  = try_write && hit_internal;
    wire dirty_clr  = actual_cache_write;
    wire dirty_next = dirty_set ? 1'b1 : (dirty_clr ? 1'b0 : dirty_int);
    dff dirty_dff (
        .clk(clk), .rst_b(rst_b),
        .en(dirty_set || dirty_clr),
        .d(dirty_next), .q(dirty_int)
    );
    assign dirty = dirty_int;

    // ---------- Data block (64 bytes) ----------
    reg [7:0] block_reg [0:63];
    generate
        for (i = 0; i < 64; i = i + 1) begin : block_assign
            assign full_block_out[i*8 +: 8] = block_reg[i];
        end
    endgenerate

    assign data_out = block_reg[byte_offset];

    // ---------- Scriere sincrona ----------
    integer idx;
    always @(posedge clk or negedge rst_b) begin
        if (!rst_b) begin
            for (idx = 0; idx < 64; idx = idx + 1)
                block_reg[idx] <= 8'h00;
        end else begin
            if (actual_cache_write) begin
                for (idx = 0; idx < 64; idx = idx + 1)
                    block_reg[idx] <= ram_block_in[idx*8 +: 8];
            end else if (try_write && hit_internal) begin
                block_reg[byte_offset] <= write_data;
            end
        end
    end

endmodule

module dff (
    input  clk,
    input  rst_b,
    input  en,
    input  d,
    output reg q
);
    always @(posedge clk or negedge rst_b) begin
        if (!rst_b) q <= 1'b0;
        else if (en) q <= d;
    end
endmodule

module comparator #(parameter N = 8) (
    input  [N-1:0] a,
    input  [N-1:0] b,
    output eq
);
    assign eq = (a == b);
endmodule
