//============================================================================
//  dd_board - Double Dragon 3 (TA-0030), The Combatribes, WWF WrestleFest (TA-0031) and their bootlegs
//  Copyright (C) 2026 Rodimus
//
//  Based on MAME ddragon3.cpp / ddragon3_v.cpp (Bryan McPhail, David Haywood)
//
//  Variants: 3 ddragon3, 4 ddragon3b, 5 ctribe, 6 wwfwfest, 7 wwfwfstb. Picture: tk_video in the dispatcher.
//============================================================================

module dd_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic        a17_inv,
    input  logic        ce_fm,
    input  logic        ce_oki,

    input  logic [63:0] in_ports,

    output chip_pool_pkg::m68k_i_t     m68k_0_i,
    input  chip_pool_pkg::m68k_o_t     m68k_0_o,
    output chip_pool_pkg::z80_i_t      z80_0_i,
    input  chip_pool_pkg::z80_o_t      z80_0_o,
    output chip_pool_pkg::ym2151_i_t   ym2151_0_i,
    input  chip_pool_pkg::ym2151_o_t   ym2151_0_o,
    output chip_pool_pkg::okim6295_i_t okim6295_0_i,
    input  chip_pool_pkg::okim6295_o_t okim6295_0_o,

    output logic [15:0] rom0_a,
    input  logic  [7:0] rom0_d,
    output logic        prg_rd,
    output logic [19:1] prg_a,
    input  logic [15:0] prg_q,
    input  logic        prg_ok,
    output logic        byte_en,
    output logic [24:0] byte_addr,
    input  logic  [7:0] byte_q,
    input  logic        byte_rdy,

    input  logic        crt_flip,
    output tk_pkg::vid_i_t vid_i,
    input  tk_pkg::vid_o_t vid_o,

    output logic signed [15:0] audio_l,
    output logic signed [15:0] audio_r,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write,

    output ram_pool_pkg::pram_i_t [13:0] pr_i,       // port A of 0-9, 11; port B of 0 1
    input  ram_pool_pkg::pram_o_t [13:0] pr_o
);

wire run = !pause;

// ------------------------------------------------------------------ main CPU
wire [23:0] a    = m68k_0_o.a[23:0];
wire [15:0] dout = m68k_0_o.d[15:0];
wire        as   = !m68k_0_o.as_n;
wire        iack = as && m68k_0_o.fc == 3'd7;
wire        mem  = as && !iack;
wire        wr_h = mem && !m68k_0_o.rw && !m68k_0_o.uds_n;
wire        wr_l = mem && !m68k_0_o.rw && !m68k_0_o.lds_n;
wire        wr   = wr_h || wr_l;

wire is3 = variant == 8'd3;
wire isb = variant == 8'd4 || variant == 8'd5;       // ddragon3b, ctribe: same map
wire isc = variant == 8'd5;
wire isw = variant == 8'd6 || variant == 8'd7;
wire isv = variant == 8'd7;

wire cs_rom = a[23:19] == 5'd0;
wire cs_wrk = a[23:14] == 10'h070;                                       // 1C0000
wire cs_map = a[23:14] == 10'h020 && !(isb && a[13:12] == 2'b01);        // 080000
wire cs_txt = isw && a[23:13] == 11'h060;                                // 0C0000
wire cs_spr = isw ? a[23:13] == 11'h061 : is3 ? a[23:12] == 12'h180 : a[23:12] == 12'h081;
wire cs_pal = isw ? a[23:16] == 8'h18 : a[23:11] == (is3 ? 13'h280 : 13'h200);
wire cs_scr = isw ? a[23:4] == 20'h10000 : a[23:4] == 20'h0C000;
wire cs_reg = isw ? a[23:6] == 18'h5000 : a[23:4] == (is3 ? 20'h10000 : 20'h14000);
wire cs_inp = isw ? cs_reg && a[5] : a[23:4] == (is3 ? 20'h10000 : 20'h18000);

// WrestleFest: palette address lines A5 and A6 are not connected
wire [13:0] pal_a = isw ? {1'b0, a[15:7], a[4:1]} : {4'd0, a[10:1]};
wire [11:0] spr_a = {isw & a[12], a[11:1]};

logic [15:0] fgx, fgy, bgx, bgy;
logic  [7:0] vreg, pri, cmd;
logic        flip, tileb, copy, cmd_wr, irq_v, irq_r;
wire   [4:0] rsel = a[5:1];
always_ff @(posedge clk) begin
    copy   <= 1'b0;
    cmd_wr <= 1'b0;
    if (vid_o.line_start && run) begin
        if (vid_o.scan[3:0] == 4'd0) irq_r <= 1'b1;
        if (vid_o.scan == 9'd248) begin
            irq_v <= 1'b1;
            copy  <= is3 || isv;
        end
    end
    if (cs_scr) case (a[3:1])
        3'd0: begin if (wr_h) fgx[15:8] <= dout[15:8]; if (wr_l) fgx[7:0] <= dout[7:0]; end
        3'd1: begin if (wr_h) fgy[15:8] <= dout[15:8]; if (wr_l) fgy[7:0] <= dout[7:0]; end
        3'd2: begin if (wr_h) bgx[15:8] <= dout[15:8]; if (wr_l) bgx[7:0] <= dout[7:0]; end
        3'd3: begin if (wr_h) bgy[15:8] <= dout[15:8]; if (wr_l) bgy[7:0] <= dout[7:0]; end
        3'd5: if (wr_l) flip  <= dout[0];
        3'd6: if (wr_l && !isw) tileb <= dout[0];
        default: ;
    endcase
    if (cs_reg && wr) begin
        if (isw) case (rsel)
            5'd0:    irq_v <= 1'b0;
            5'd1:    irq_r <= 1'b0;
            5'd4:    copy  <= 1'b1;
            5'd6:    begin cmd <= dout[7:0]; cmd_wr <= 1'b1; end
            5'd8:    if (wr_l) pri <= dout[7:0];
            default: ;
        endcase
        else case (a[3:1])
            3'd0:    if (wr_l) vreg <= dout[7:0];
            3'd1:    if (wr_l) begin cmd <= dout[7:0]; cmd_wr <= 1'b1; end
            3'd2:    irq_v <= 1'b0;
            3'd3:    irq_r <= 1'b0;
            3'd4:    copy  <= isb;
            default: ;
        endcase
    end
    if (reset) begin
        {fgx, fgy, bgx, bgy, vreg, pri, cmd} <= '0;
        {flip, tileb, irq_v, irq_r, copy, cmd_wr} <= '0;
    end
end

wire [7:0] p1  = in_ports[7:0];
wire [7:0] p2  = in_ports[15:8];
wire [7:0] p3  = in_ports[23:16];
wire [7:0] p4  = in_ports[31:24];
wire [7:0] sys = in_ports[39:32];
wire [7:0] sw1 = in_ports[47:40];
wire [7:0] sw2 = in_ports[55:48];
wire       vb  = vid_o.scan >= 9'd248 || vid_o.scan < 9'd8;
logic [15:0] din;
always_comb begin
    din = 16'd0;
    if (cs_rom)      din = prg_q;
    else if (cs_wrk) din = {pr_o[0].a_q, pr_o[1].a_q};
    else if (cs_map) din = {pr_o[4].a_q, pr_o[5].a_q};
    else if (cs_txt) din = {8'd0, pr_o[7].a_q};
    else if (cs_spr) din = {pr_o[8].a_q, pr_o[9].a_q};
    else if (cs_pal) din = {pr_o[2].a_q, pr_o[3].a_q};
    else if (cs_inp) case (a[2:1])
        2'd0:    din = is3 ? {p2, p1} : isw ? {2'b11, sw2[7:6], 2'b11, sys[1:0], p1} : {2'b11, sw1[7:6], isc ? vb : 1'b1, sys[2:0], p1};
        2'd1:    din = is3 ? {8'hFF, sys} : isw ? {2'b00, sw2[5:0], p2} : {2'b11, sw1[5:0], p2};
        2'd2:    din = is3 ? {sw2, sw1} : isw ? {2'b00, sw1[5:0], p3} : {2'b11, sw2[5:0], p3};
        default: din = is3 ? {8'hFF, p3} : isw ? {5'h1F, !vb, sw1[7:6], p4} : {6'h3F, sw2[7:6], 8'hFF};
    endcase
    else if (cs_scr) case (a[3:1])
        3'd0:    din = fgx;
        3'd1:    din = fgy;
        3'd2:    din = bgx;
        3'd3:    din = bgy;
        3'd5:    din = {15'd0, flip};
        3'd6:    din = {15'd0, tileb};
        default: ;
    endcase
end
assign prg_rd = mem && m68k_0_o.rw && cs_rom;
assign prg_a  = {1'b0, a[18:1]};
wire [2:0] level = isw ? (irq_v ? 3'd3 : irq_r ? 3'd2 : 3'd0) : irq_v ? 3'd6 : irq_r ? 3'd5 : 3'd0;
assign m68k_0_i.d       = {16'd0, din};
assign m68k_0_i.dtack_n = !(mem && (!prg_rd || prg_ok));
assign m68k_0_i.dsack_n = 2'b11;
assign m68k_0_i.sterm_n = 1'b1;
assign m68k_0_i.berr_n  = 1'b1;
assign m68k_0_i.halt_n  = !reset;
assign m68k_0_i.reset_n = !reset;
assign m68k_0_i.vpa_n   = !iack;
assign m68k_0_i.avec_n  = 1'b1;
assign m68k_0_i.cdis_n  = 1'b1;
assign m68k_0_i.ipl_n   = ~level;
assign m68k_0_i.br_n    = 1'b1;
assign m68k_0_i.bgack_n = 1'b1;
assign m68k_0_i.mode    = 1'b0;

// ------------------------------------------------------------------ picture
// layer A = foreground RAM, layer B = background RAM
// WrestleFest pri (written: 78, 7B, 7C): bits 2:0 not 0 = A below B, scroll registers exchanged; bit 2 = sprites between them
wire swap = isw && pri[2:0] != 3'd0;
always_comb begin
    vid_i          = '0;
    vid_i.wf       = isw;
    vid_i.text     = isw;
    vid_i.big      = isw;
    vid_i.rgb555   = is3 || variant == 8'd4;
    vid_i.flip     = flip ^ crt_flip;
    vid_i.tileb    = tileb;
    vid_i.spr_copy = copy;
    vid_i.spr_x2   = isv;
    vid_i.brt      = 8'hFF;
    vid_i.sxa      = (swap ? bgx[8:0] : fgx[8:0]) - (isv ? 9'd4 : 9'd0);
    vid_i.sya      = swap ? bgy[8:0] : fgy[8:0];
    vid_i.sxb      = (swap ? fgx[8:0] : bgx[8:0]) - (!isv ? 9'd0 : swap ? 9'd2 : 9'd4);
    vid_i.syb      = swap ? fgy[8:0] : bgy[8:0];
    if (isw) begin
        vid_i.bot_a = swap;
        vid_i.top_f = pri[2];
    end else if (isc) begin
        vid_i.bot_a = vreg[3];
        vid_i.top_f = vreg[3];
    end else begin
        vid_i.bot_a = vreg[6:5] == 2'b11;
        vid_i.top_f = !vreg[6];
    end
end

// ------------------------------------------------------------------ sound
logic [12:0] snd_a;
logic  [7:0] snd_d;
logic        snd_we;
tk_sound snd
(
    .clk(clk), .reset(reset), .ce_fm(ce_fm), .ce_oki(ce_oki),
    .low_map(isc), .mono(isw), .a17_inv(a17_inv), .fm_vol(isw ? 8'd85 : isc ? 8'd154 : 8'd64), .oki_vol(isw ? 8'd169 : isc ? 8'd102 : 8'd192),
    .cmd_wr(cmd_wr), .cmd(cmd),
    .z80_i(z80_0_i), .z80_o(z80_0_o), .ym_i(ym2151_0_i), .ym_o(ym2151_0_o), .oki_i(okim6295_0_i), .oki_o(okim6295_0_o),
    .rom_a(rom0_a), .rom_d(rom0_d), .byte_en(byte_en), .byte_addr(byte_addr), .byte_q(byte_q), .byte_rdy(byte_rdy),
    .ram_a(snd_a), .ram_d(snd_d), .ram_we(snd_we), .ram_q(pr_o[11].a_q),
    .audio_l(audio_l), .audio_r(audio_r)
);

// ------------------------------------------------------------------ RAM pool
always_comb begin
    pr_i = '0;
    pr_i[0].a_addr = {1'b0, 2'd0, a[13:1]};
    pr_i[0].a_d    = dout[15:8];
    pr_i[0].a_we   = wr_h && cs_wrk;
    pr_i[1].a_addr = {1'b0, 2'd0, a[13:1]};
    pr_i[1].a_d    = dout[7:0];
    pr_i[1].a_we   = wr_l && cs_wrk;
    pr_i[0].b_addr = {1'b0, hs_address[15:1]};
    pr_i[0].b_d    = hs_data_in;
    pr_i[0].b_we   = hs_write && !hs_address[0];
    pr_i[1].b_addr = {1'b0, hs_address[15:1]};
    pr_i[1].b_d    = hs_data_in;
    pr_i[1].b_we   = hs_write && hs_address[0];
    pr_i[2].a_addr = {2'd0, pal_a};
    pr_i[2].a_d    = dout[15:8];
    pr_i[2].a_we   = wr_h && cs_pal;
    pr_i[3].a_addr = {2'd0, pal_a};
    pr_i[3].a_d    = dout[7:0];
    pr_i[3].a_we   = wr_l && cs_pal;
    pr_i[4].a_addr = {3'd0, a[13:1]};
    pr_i[4].a_d    = dout[15:8];
    pr_i[4].a_we   = wr_h && cs_map;
    pr_i[5].a_addr = {3'd0, a[13:1]};
    pr_i[5].a_d    = dout[7:0];
    pr_i[5].a_we   = wr_l && cs_map;
    pr_i[6].a_addr = {4'd0, a[12:1]};
    pr_i[6].a_d    = 8'd0;
    pr_i[6].a_we   = wr && cs_txt;
    pr_i[7].a_addr = {4'd0, a[12:1]};                 // byte writes land in the low byte from either half
    pr_i[7].a_d    = dout[7:0];
    pr_i[7].a_we   = wr && cs_txt;
    pr_i[8].a_addr = {4'd0, spr_a};
    pr_i[8].a_d    = dout[15:8];
    pr_i[8].a_we   = wr_h && cs_spr;
    pr_i[9].a_addr = {4'd0, spr_a};
    pr_i[9].a_d    = dout[7:0];
    pr_i[9].a_we   = wr_l && cs_spr;
    pr_i[11].a_addr = {3'd0, snd_a};
    pr_i[11].a_d    = snd_d;
    pr_i[11].a_we   = snd_we;
end
assign hs_data_out = hs_address[0] ? pr_o[1].b_q : pr_o[0].b_q;

endmodule
