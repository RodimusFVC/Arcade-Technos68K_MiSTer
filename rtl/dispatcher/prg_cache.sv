//============================================================================
//  prg_cache.sv - 68000 program read port on the DDR3 image, through one ddr_row_cache
//  Copyright (C) 2026 Rodimus
//
//  The program is two byte planes in the index-0 image: even bytes at 000000, odd bytes at 080000 (512K each).
//  Hold rd and a until ok; q is latched and stays valid until rd falls or a changes. The two rows of the word being
//  read are fetched first, then the sweep loads the next row of each plane.
//============================================================================

module prg_cache #(
    parameter int IW = 11                        // cache rows = 2^IW
)
(
    input  logic        clk,
    input  logic        reset,

    input  logic        rd,
    input  logic [19:1] a,
    output logic [15:0] q,
    output logic        ok,

    output logic        rr_req,
    output logic [24:0] rr_addr,
    input  logic        rr_gnt,
    input  logic        rr_rdy,
    input  logic [63:0] rr_q,

    output ram_pool_pkg::pram_i_t [1:0] pr_i,
    input  ram_pool_pkg::pram_o_t [1:0] pr_o
);

localparam int RB = 17;

logic [19:1] a_q;
logic        rd_p, sel, sel_q, tgl, have_e, have_o;
logic  [7:0] rd_q;
logic        rd_hit;
logic  [1:0] sw_row;
wire         same    = rd && rd_p && a == a_q;       // the lookup made in the previous clock was for this word
wire  [15:0] nxt_row = a_q[19:4] + {15'd0, sw_row[1]};
wire  [24:0] rd_ix   = {5'd0, sel, a};
wire  [24:0] sw_ix   = {5'd0, sw_row[0], nxt_row, 3'd0};

// even and odd byte are looked up in turns, one per clock, until each has hit
assign sel = !same ? 1'b0 : have_e ? 1'b1 : have_o ? 1'b0 : tgl;
assign ok  = have_e && have_o && same;

always_ff @(posedge clk) begin
    a_q   <= a;
    rd_p  <= rd && !reset;
    sel_q <= sel;
    tgl   <= !sel;
    if (!same || reset) begin
        have_e <= 1'b0;
        have_o <= 1'b0;
    end else if (rd_hit) begin
        if (!sel_q && !have_e) begin
            q[15:8] <= rd_q;
            have_e  <= 1'b1;
        end
        if (sel_q && !have_o) begin
            q[7:0] <= rd_q;
            have_o <= 1'b1;
        end
    end
end

ddr_row_cache #(.IW(IW), .RB(RB), .SWB(2)) cache
(
    .clk(clk), .reset(reset), .en(1'b1),
    .ann_valid(1'b0), .ann_ix(25'd0),
    .rd_ix(rd_ix), .rd_need(rd && !ok),
    .sw_row(sw_row), .sw_ix(sw_ix),
    .rd_q(rd_q), .rd_hit(rd_hit),
    .rr_req(rr_req), .rr_addr(rr_addr), .rr_gnt(rr_gnt), .rr_rdy(rr_rdy), .rr_q(rr_q),
    .pr_i(pr_i), .pr_o(pr_o)
);

endmodule
