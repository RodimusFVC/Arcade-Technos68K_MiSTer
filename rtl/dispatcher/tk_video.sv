//============================================================================
//  tk_video - raster and picture of Double Dragon 3, The Combatribes, WWF WrestleFest and Shadow Force
//  Copyright (C) 2026 Rodimus
//
//  28 MHz board crystal: 7 MHz dots, 448 x 272, picture 320 x 240 (lines 08-F7). Line `scan` is drawn into one line buffer
//  while line scan - 1 is shown from the other, so a register written during line n acts from line n + 1.
//============================================================================
module tk_video
(
    input  logic        clk,
    input  logic        reset,
    input  tk_pkg::vid_i_t v,
    output tk_pkg::vid_o_t o,
    input  logic  [3:0] h_adj, v_adj,
    output logic        ce_pix,

    output logic  [1:0]       rr_req,
    output logic  [1:0][24:0] rr_addr,
    input  logic  [1:0]       rr_gnt,
    input  logic  [1:0]       rr_rdy,
    input  logic [63:0]       rr_q,

    output logic [12:0] map_a,
    input  logic [15:0] map_q,
    output logic [11:0] txt_a,
    input  logic  [7:0] txt_q,
    output logic [11:0] src_a,          // sprite list, low bytes
    input  logic  [7:0] src_q,
    output logic [11:0] buf_wa, buf_ra, // its buffer
    output logic  [7:0] buf_d,
    output logic        buf_we,
    input  logic  [7:0] buf_q,
    output logic [13:0] ca_a, cb_a,     // tile cache
    output logic  [7:0] ca_d,
    output logic        ca_we,
    input  logic  [7:0] ca_q, cb_q,
    output logic [10:0] lw_a, lr_a,     // line buffers
    output logic [15:0] lw_d,
    output logic        lw_we, lr_we,
    input  logic [15:0] lr_q,
    output logic [13:0] pal_a,
    input  logic [15:0] pal_q,

    output logic  [7:0] r, g, b,
    output logic        hs, vs, hblank, vblank,
    output logic  [1:0] late
);

// ------------------------------------------------------------------ raster
logic [3:0] pph;
logic [8:0] hc, scan, dl;               // dl = line shown
logic       start, start_q, bank;
wire        dot       = pph == 4'd6;
wire        line_tick = dot && hc == 9'd447;
assign ce_pix = dot;
assign o.scan       = scan;
assign o.line_start = start;

tk_pkg::vid_i_t vl;                     // registers as they are at the start of the line
always_ff @(posedge clk) begin
    start   <= line_tick;
    start_q <= start;
    pph     <= dot ? 4'd0 : pph + 4'd1;
    if (dot) hc <= hc == 9'd447 ? 9'd0 : hc + 9'd1;
    if (line_tick) begin
        scan <= scan == 9'd271 ? 9'd0 : scan + 9'd1;
        dl   <= scan;
        bank <= !bank;
    end
    if (start) vl <= v;
    if (reset) begin
        pph     <= '0;
        hc      <= '0;
        scan    <= '0;
        dl      <= 9'd271;
        start   <= 1'b0;
        start_q <= 1'b0;
        bank    <= 1'b0;
        vl      <= '0;
    end
end
wire [7:0] line = scan[7:0] ^ {8{vl.flip}};

// ------------------------------------------------------------------ sprite list copy
logic [12:0] cp;
logic        cp_v;
logic [11:0] cp_a;
assign src_a  = cp[11:0];
assign buf_wa = cp_a;
assign buf_d  = src_q;
assign buf_we = cp_v;
always_ff @(posedge clk) begin
    cp_v <= !cp[12];
    cp_a <= cp[11:0];
    if (!cp[12]) cp <= cp + 13'd1;
    if (v.spr_copy) cp <= '0;
    if (reset) begin
        cp   <= 13'h1000;
        cp_v <= 1'b0;
    end
end

// ------------------------------------------------------------------ layers and sprites
logic  [9:0] tw_a, sw_a;
logic [15:0] tw_d, sw_d;
logic        tw_we, sw_we;
tk_tiles tiles
(
    .clk(clk), .reset(reset), .v(vl), .start(start_q), .line(line), .bank(bank), .late(late[0]),
    .rr_req(rr_req[0]), .rr_addr(rr_addr[0]), .rr_gnt(rr_gnt[0]), .rr_rdy(rr_rdy[0]), .rr_q(rr_q),
    .map_a(map_a), .map_q(map_q), .txt_a(txt_a), .txt_q(txt_q),
    .ca_a(ca_a), .ca_d(ca_d), .ca_we(ca_we), .ca_q(ca_q), .cb_a(cb_a), .cb_q(cb_q),
    .lw_a(tw_a), .lw_d(tw_d), .lw_we(tw_we)
);
tk_sprites spr
(
    .clk(clk), .reset(reset), .v(vl), .start(start_q), .line(line), .bank(bank), .late(late[1]),
    .rr_req(rr_req[1]), .rr_addr(rr_addr[1]), .rr_gnt(rr_gnt[1]), .rr_rdy(rr_rdy[1]), .rr_q(rr_q),
    .la(buf_ra), .lq(buf_q),
    .lw_a(sw_a), .lw_d(sw_d), .lw_we(sw_we), .lw_busy(tw_we)
);
assign lw_a  = tw_we ? {1'b0, tw_a} : {1'b1, sw_a};
assign lw_d  = tw_we ? tw_d : sw_d;
assign lw_we = tw_we || sw_we;

// ------------------------------------------------------------------ display
wire  [8:0] dx = vl.flip ? 9'd319 - hc : hc;
logic [15:0] tl, sl;
logic  [7:0] cr, cg, cb;
logic  [7:0] rt, gt;
logic [15:0] mul;
logic        hb1 = 1'b1, vb1 = 1'b1, hs1 = 1'b0, vs1 = 1'b0;
wire         sp_on = sl[15] && !(sl[14] && tl[14]);
wire   [4:0] r5 = pal_q[4:0], g5 = pal_q[9:5], b5 = pal_q[14:10];
wire   [8:0] gain = {1'b0, vl.brt} + {8'd0, vl.brt[7]};
assign lr_a  = {pph != 4'd0, !bank, dx};
assign lr_we = pph == 4'd2 && hc < 9'd320;
always_ff @(posedge clk) begin
    case (pph)
        4'd0: begin rt <= mul[15:8]; mul <= {8'd0, cg} * {7'd0, gain}; end
        4'd1: begin gt <= mul[15:8]; mul <= {8'd0, cb} * {7'd0, gain}; tl <= lr_q; end
        4'd2: begin
            sl     <= lr_q;
            r      <= rt;
            g      <= gt;
            b      <= mul[15:8];
            hblank <= hb1;
            vblank <= vb1;
            hs     <= hs1;
            vs     <= vs1;
        end
        4'd3: begin
            pal_a <= tl[15] || !sp_on ? tl[13:0] : vl.sf ? {2'b01, sl[11:0]} : vl.wf ? {6'b000100, sl[7:0]} : {6'd0, sl[7:0]};
        end
        4'd5: begin
            cr <= vl.rgb555 ? {r5, r5[4:2]} : {2{pal_q[3:0]}};
            cg <= vl.rgb555 ? {g5, g5[4:2]} : {2{pal_q[7:4]}};
            cb <= vl.rgb555 ? {b5, b5[4:2]} : {2{pal_q[11:8]}};
        end
        4'd6: mul <= {8'd0, cr} * {7'd0, gain};
        default: ;
    endcase
    if (reset) begin
        hblank <= 1'b1;
        vblank <= 1'b1;
    end
end

wire [8:0] hs_at = 9'd364 + {{5{h_adj[3]}}, h_adj};
wire [8:0] vs_at = 9'd260 + {{5{v_adj[3]}}, v_adj};
always_ff @(posedge clk) if (pph == 4'd5) begin
    hb1 <= hc >= 9'd320;
    vb1 <= dl < 9'd8 || dl >= 9'd248;
    hs1 <= hc >= hs_at && hc < hs_at + 9'd33;
    if (hc == hs_at) vs1 <= dl >= vs_at && dl < vs_at + 9'd3;
end

endmodule
