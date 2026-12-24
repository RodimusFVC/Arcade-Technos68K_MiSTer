//============================================================================
//  ws_board - WWF Superstars (TA-0024) and its bootlegs
//  Copyright (C) 2026 Rodimus
//
//  Based on MAME wwfsstar.cpp (David Haywood, R. Belmont)
//
//  6 MHz dots, 384 x 272. The scan counter runs 0-271, the video address counter 08-FF then E8-FF; picture = 08-F7.
//  RAM pool: 0 1 work RAM, 2 3 palette, 4 5 background map, 6 7 text map, 8 9 sprite list, 11 sound, 13 sprite line buffers.
//  Port B of the low blocks belongs to the picture; 6 port B upper half = text tags and line buffers.
//============================================================================

module ws_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    output logic        ce_pix,

    input  logic        ce_p,                        // 68000 phase enables (the CPU slot gets the same ones)
    input  logic        ce_n,
    input  logic        ce_fm,                       // 3.579545 MHz: Z80, FM
    input  logic        ce_oki,                      // ADPCM chip clock

    input  logic [63:0] in_ports,

    output chip_pool_pkg::m68k_i_t     m68k_0_i,
    input  chip_pool_pkg::m68k_o_t     m68k_0_o,
    output chip_pool_pkg::z80_i_t      z80_0_i,
    input  chip_pool_pkg::z80_o_t      z80_0_o,
    output chip_pool_pkg::ym2151_i_t   ym2151_0_i,
    input  chip_pool_pkg::ym2151_o_t   ym2151_0_o,
    output chip_pool_pkg::ym2203sv_i_t ym2203_0_i,
    input  chip_pool_pkg::ym2203sv_o_t ym2203_0_o,
    output chip_pool_pkg::ym2203sv_i_t ym2203_1_i,
    input  chip_pool_pkg::ym2203sv_o_t ym2203_1_o,
    output chip_pool_pkg::okim6295_i_t okim6295_0_i,
    input  chip_pool_pkg::okim6295_o_t okim6295_0_o,

    output logic [15:0] rom0_a,                      // Z80 program, one clk
    input  logic  [7:0] rom0_d,
    output logic        prg_rd,                      // 68000 program: hold prg_rd + prg_a until prg_ok
    output logic [19:1] prg_a,
    input  logic [15:0] prg_q,
    input  logic        prg_ok,
    output logic  [3:0] row_req,                     // DDR3 rows (rom_rows clients): pulse, addr held until gnt
    output logic  [3:0][24:0] row_addr,
    input  logic  [3:0] row_gnt,
    input  logic  [3:0] row_rdy,
    input  logic [63:0] row_q,
    output logic        byte_en,                     // DDR3 bytes (ADPCM)
    output logic [24:0] byte_addr,
    input  logic  [7:0] byte_q,
    input  logic        byte_rdy,
    output logic        vram_we,                     // DDR3 RAM writes: pulse while vram_wbusy is low
    output logic [24:0] vram_addr,
    output logic [63:0] vram_din,
    output logic  [7:0] vram_be,
    input  logic        vram_wbusy,

    input  logic        crt_flip,
    input  logic  [3:0] h_adj,
    input  logic  [3:0] v_adj,

    output logic  [7:0] video_r,
    output logic  [7:0] video_g,
    output logic  [7:0] video_b,
    output logic        video_hs,
    output logic        video_vs,
    output logic        video_hblank,
    output logic        video_vblank,

    output logic signed [15:0] audio_l,
    output logic signed [15:0] audio_r,

    input  logic [15:0] hs_address,                  // byte offset in the work RAM: bit 0 = 0 -> block 0, 1 -> block 1
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write,

    output ram_pool_pkg::pram_i_t [13:0] pr_i,
    input  ram_pool_pkg::pram_o_t [13:0] pr_o
);

wire run  = !pause;
wire is2  = variant == 8'd2;                         // 2 x YM2203

// ------------------------------------------------------------------ raster
logic [3:0] pph;                                     // clock within the dot, 0-7
logic [8:0] hc, idx;                                 // idx: scan line - 8
wire        dot       = pph == 4'd7;
wire        line_tick = dot && hc == 9'd383;
wire  [8:0] idx_n     = idx == 9'd271 ? 9'd0 : idx + 9'd1;
logic       flip_r, start, bank;
wire        flip      = flip_r ^ crt_flip;
wire  [7:0] line_u    = idx_n[7:0] + 8'd8;
wire  [7:0] line_n    = (idx_n < 9'd248 ? line_u : line_u - 8'd16) ^ {8{flip}};
assign ce_pix = dot;
always_ff @(posedge clk) begin
    start <= line_tick;
    pph   <= dot ? 4'd0 : pph + 4'd1;
    if (dot) hc <= hc == 9'd383 ? 9'd0 : hc + 9'd1;
    if (line_tick) begin
        idx  <= idx_n;
        bank <= !bank;
    end
    if (reset) begin
        pph   <= '0;
        hc    <= '0;
        idx   <= '0;
        start <= 1'b0;
        bank  <= 1'b0;
    end
end

// ------------------------------------------------------------------ main CPU
wire [23:0] a    = m68k_0_o.a[23:0];
wire [15:0] dout = m68k_0_o.d[15:0];
wire        as   = !m68k_0_o.as_n;
wire        iack = as && m68k_0_o.fc == 3'd7;
wire        mem  = as && !iack;
wire        wr_h = mem && !m68k_0_o.rw && !m68k_0_o.uds_n;
wire        wr_l = mem && !m68k_0_o.rw && !m68k_0_o.lds_n;
wire        cs_rom = a[23:18] == 6'd0;
wire        cs_fg  = a[23:12] == 12'h080;
wire        cs_bg  = a[23:12] == 12'h0C0;
wire        cs_spr = a[23:10] == 14'h0400;
wire        cs_pal = a[23:10] == 14'h0500;
wire        cs_io  = a[23:4]  == 20'h18000;
wire        cs_wrk = a[23:14] == 10'h070;

logic       irq5, irq6, vb, nmi;
logic [8:0] scx, scy;
logic [7:0] latch;
wire        snd_rd;
always_ff @(posedge clk) begin
    if (snd_rd) nmi <= 1'b0;
    if (cs_io) begin
        if ((wr_h || wr_l) && a[3:1] == 3'd0) irq6 <= 1'b0;
        if ((wr_h || wr_l) && a[3:1] == 3'd1) irq5 <= 1'b0;
        if (wr_l && a[3:1] == 3'd2) scx[7:0] <= dout[7:0];
        if (wr_h && a[3:1] == 3'd2) scx[8]   <= dout[8];
        if (wr_l && a[3:1] == 3'd3) scy[7:0] <= dout[7:0];
        if (wr_h && a[3:1] == 3'd3) scy[8]   <= dout[8];
        if (wr_l && a[3:1] == 3'd4) begin
            latch <= dout[7:0];
            nmi   <= 1'b1;
        end
        if (wr_l && a[3:1] == 3'd5) flip_r <= dout[0];
    end
    if (line_tick && run) begin
        if (idx_n[3:0] == 4'd8) irq5 <= 1'b1;
        if (idx_n == 9'd232) begin
            vb   <= 1'b1;
            irq6 <= 1'b1;
        end
        if (idx_n == 9'd264) vb <= 1'b0;
    end
    if (reset) begin
        {irq5, irq6, vb, nmi, flip_r} <= '0;
        {scx, scy, latch} <= '0;
    end
end

wire [7:0] p1  = in_ports[7:0];
wire [7:0] p2  = in_ports[15:8];
wire [7:0] sys = {in_ports[39:33], vb};
wire [7:0] sw1 = in_ports[47:40];
wire [7:0] sw2 = in_ports[55:48];
logic [15:0] din;
always_comb begin
    din = 16'd0;
    if (cs_rom)      din = prg_q;
    else if (cs_fg)  din = {pr_o[6].a_q, pr_o[7].a_q};
    else if (cs_bg)  din = {pr_o[4].a_q, pr_o[5].a_q};
    else if (cs_spr) din = {pr_o[8].a_q, pr_o[9].a_q};
    else if (cs_wrk) din = {pr_o[0].a_q, pr_o[1].a_q};
    else if (cs_io) case (a[3:1])
        3'd0:    din = {8'd0, sw1};
        3'd1:    din = {8'd0, sw2};
        3'd2:    din = {8'd0, p1};
        3'd3:    din = {8'd0, p2};
        3'd4:    din = {8'd0, sys};
        default: ;
    endcase
end
assign prg_rd = mem && m68k_0_o.rw && cs_rom;
assign prg_a  = {2'd0, a[17:1]};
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
assign m68k_0_i.ipl_n   = irq6 ? 3'b001 : irq5 ? 3'b010 : 3'b111;
assign m68k_0_i.br_n    = 1'b1;
assign m68k_0_i.bgack_n = 1'b1;
assign m68k_0_i.mode    = 1'b0;

// ------------------------------------------------------------------ picture: line n + 1 is drawn while line n is shown
wire        dslot = pph == 4'd0 && !hc[8];
wire  [7:0] dx    = hc[7:0] ^ {8{flip}};
logic [7:0] txt_p, bg_p, spr_p;
logic [12:0] txt_a, bg_a;
logic  [7:0] txt_d, bg_d, lw_d;
logic        txt_we, bg_we, lw_we, lr_we, txt_hi;
logic  [8:0] spr_a, lw_a, lr_a;
logic  [2:0] late;
always_ff @(posedge clk) txt_hi <= txt_a[12];

ws_layer txt
(
    .clk(clk), .reset(reset), .en(1'b1), .text(1'b1), .base(25'h0120000),
    .start(start), .up(flip), .line(line_n), .sx(9'd0), .sy(9'd0), .wbank(bank), .dslot(dslot), .dx(dx), .dpix(txt_p), .late(late[0]),
    .rr_req(row_req[0]), .rr_addr(row_addr[0]), .rr_gnt(row_gnt[0]), .rr_rdy(row_rdy[0]), .rr_q(row_q),
    .ra(txt_a), .rd(txt_d), .rwe(txt_we), .rq(txt_hi ? pr_o[6].b_q : pr_o[7].b_q)
);
ws_layer bg
(
    .clk(clk), .reset(reset), .en(1'b1), .text(1'b0), .base(25'h0200000),
    .start(start), .up(flip), .line(line_n), .sx(scx), .sy(scy), .wbank(bank), .dslot(dslot), .dx(dx), .dpix(bg_p), .late(late[1]),
    .rr_req(row_req[1]), .rr_addr(row_addr[1]), .rr_gnt(row_gnt[1]), .rr_rdy(row_rdy[1]), .rr_q(row_q),
    .ra(bg_a), .rd(bg_d), .rwe(bg_we), .rq(pr_o[5].b_q)
);
ws_sprites spr
(
    .clk(clk), .reset(reset), .en(1'b1), .base(25'h0800000),
    .start(start), .line(line_n), .wbank(bank), .dslot(dslot), .dx(dx), .dpix(spr_p), .late(late[2]),
    .rr_req(row_req[2]), .rr_addr(row_addr[2]), .rr_gnt(row_gnt[2]), .rr_rdy(row_rdy[2]), .rr_q(row_q),
    .la(spr_a), .lq(pr_o[9].b_q), .wa(lw_a), .wd(lw_d), .wwe(lw_we), .da(lr_a), .dwe(lr_we), .dq(pr_o[13].b_q)
);
assign row_req[3]  = 1'b0;
assign row_addr[3] = '0;

logic [8:0] ci;
always_ff @(posedge clk) begin
    if (pph == 4'd2)
        ci <= txt_p[3:0] != 4'd0 ? {1'b0, txt_p} : spr_p[3:0] != 4'd0 ? 9'd128 + {1'b0, spr_p} : {2'b10, bg_p[6:0]};
    if (pph == 4'd5) begin
        video_r <= {2{pr_o[3].b_q[3:0]}};
        video_g <= {2{pr_o[3].b_q[7:4]}};
        video_b <= {2{pr_o[2].b_q[3:0]}};
    end
end

wire [8:0] hs_at = 9'd296 + {{5{h_adj[3]}}, h_adj};
wire [8:0] vs_at = 9'd254 + {{5{v_adj[3]}}, v_adj};
always_ff @(posedge clk) if (pph == 4'd5) begin
    video_hblank <= hc[8];
    video_vblank <= idx >= 9'd240;
    video_hs     <= hc >= hs_at && hc < hs_at + 9'd28;
    if (hc == hs_at) video_vs <= idx >= vs_at && idx < vs_at + 9'd3;
end

// ------------------------------------------------------------------ sound CPU
wire [15:0] za   = z80_0_o.a;
wire  [7:0] zdo  = z80_0_o.dout;
wire        zmem = !z80_0_o.mreq_n && z80_0_o.rfsh_n;
wire        zwr  = zmem && !z80_0_o.wr_n;
wire        zrd  = zmem && !z80_0_o.rd_n;
wire        z_ym  = za[15:1] == 15'h4400;
wire        z_ym2 = za[15:1] == 15'h4401;
wire        z_oki = za == 16'h9800;
logic       zwr_q;
always_ff @(posedge clk) zwr_q <= zwr;
assign snd_rd        = zrd && za == 16'hA000;
assign rom0_a        = {1'b0, za[14:0]};
assign z80_0_i.ce    = ce_fm;
assign z80_0_i.nmi_n = !nmi;
assign z80_0_i.int_n = is2 ? ym2203_0_o.irq_n : ym2151_0_o.irq_n;
assign z80_0_i.di    = !za[15] ? rom0_d : za[15:11] == 5'b1000_0 ? pr_o[11].a_q :
                       z_ym ? (is2 ? ym2203_0_o.dout : ym2151_0_o.dout) : z_ym2 && is2 ? ym2203_1_o.dout :
                       z_oki ? okim6295_0_o.dout : za == 16'hA000 ? latch : 8'hFF;

assign ym2151_0_i.rst  = reset;
assign ym2151_0_i.ce   = ce_fm && !is2;
assign ym2151_0_i.cs_n = !(zwr && z_ym && !is2);
assign ym2151_0_i.we_n = !(zwr && z_ym && !is2);
assign ym2151_0_i.rd_n = 1'b1;
assign ym2151_0_i.a0   = za[0];
assign ym2151_0_i.din  = zdo;
assign ym2151_0_i.ic_n = 1'b1;

assign ym2203_0_i.rst    = reset;
assign ym2203_0_i.ce     = ce_fm && is2;
assign ym2203_0_i.ic_n   = 1'b1;
assign ym2203_0_i.cs_n   = !(zwr && z_ym && is2);
assign ym2203_0_i.we_n   = !(zwr && z_ym && is2);
assign ym2203_0_i.rd_n   = 1'b1;
assign ym2203_0_i.a0     = za[0];
assign ym2203_0_i.din    = zdo;
assign ym2203_0_i.ioa_in = 8'hFF;
assign ym2203_0_i.iob_in = 8'hFF;
assign ym2203_1_i.rst    = reset;
assign ym2203_1_i.ce     = ce_fm && is2;
assign ym2203_1_i.ic_n   = 1'b1;
assign ym2203_1_i.cs_n   = !(zwr && z_ym2 && is2);
assign ym2203_1_i.we_n   = !(zwr && z_ym2 && is2);
assign ym2203_1_i.rd_n   = 1'b1;
assign ym2203_1_i.a0     = za[0];
assign ym2203_1_i.din    = zdo;
assign ym2203_1_i.ioa_in = 8'hFF;
assign ym2203_1_i.iob_in = 8'hFF;

assign okim6295_0_i.reset    = reset;
assign okim6295_0_i.cen      = ce_oki;
assign okim6295_0_i.pin7     = 1'b1;
assign okim6295_0_i.vrst     = 1'b0;
assign okim6295_0_i.wr       = zwr && !zwr_q && z_oki;
assign okim6295_0_i.din      = zdo;
assign okim6295_0_i.rom_data = byte_q;
assign okim6295_0_i.rom_ok   = byte_rdy;
assign byte_en   = okim6295_0_o.rom_rd;
assign byte_addr = 25'h0140000 + {7'd0, okim6295_0_o.rom_addr};

// FM and SSG 0.45, ADPCM 0.47 per side
wire signed [16:0] fm2   = {ym2203_0_o.fm[15], ym2203_0_o.fm} + {ym2203_1_o.fm[15], ym2203_1_o.fm};
wire signed [16:0] fm_l  = is2 ? fm2 : {ym2151_0_o.left[15], ym2151_0_o.left};
wire signed [16:0] fm_r  = is2 ? fm2 : {ym2151_0_o.right[15], ym2151_0_o.right};
wire signed [24:0] fm_lg = fm_l * 8'sd115;
wire signed [24:0] fm_rg = fm_r * 8'sd115;
wire signed [27:0] oki_g = okim6295_0_o.sample * 8'sd120;
wire        [16:0] ssg   = {3'd0, ym2203_0_o.ssg_a} + {3'd0, ym2203_0_o.ssg_b} + {3'd0, ym2203_0_o.ssg_c}
                         + {3'd0, ym2203_1_o.ssg_a} + {3'd0, ym2203_1_o.ssg_b} + {3'd0, ym2203_1_o.ssg_c};
logic signed [30:0] ssg_dc;
wire signed [19:0] ssg_s = $signed({4'd0, ssg[16:1]});
wire signed [19:0] ssg_x = ssg_s - {{1{ssg_dc[30]}}, ssg_dc[30:12]};
logic signed [20:0] base_m, mix_l, mix_r;
always_ff @(posedge clk) begin
    if (line_tick) ssg_dc <= ssg_dc + {{11{ssg_x[19]}}, ssg_x};
    base_m  <= {{2{oki_g[27]}}, oki_g[27:9]} + (is2 ? {ssg_x[19], ssg_x} : 21'sd0);
    mix_l   <= {{4{fm_lg[24]}}, fm_lg[24:8]} + base_m;
    mix_r   <= {{4{fm_rg[24]}}, fm_rg[24:8]} + base_m;
    audio_l <= mix_l > 21'sd32767 ? 16'sd32767 : mix_l < -21'sd32768 ? -16'sd32768 : mix_l[15:0];
    audio_r <= mix_r > 21'sd32767 ? 16'sd32767 : mix_r < -21'sd32768 ? -16'sd32768 : mix_r[15:0];
    if (reset) ssg_dc <= '0;
end

// ------------------------------------------------------------------ RAM pool
always_comb begin
    pr_i = '0;
    pr_i[0].a_addr = {3'd0, a[13:1]};
    pr_i[0].a_d    = dout[15:8];
    pr_i[0].a_we   = wr_h && cs_wrk;
    pr_i[1].a_addr = {3'd0, a[13:1]};
    pr_i[1].a_d    = dout[7:0];
    pr_i[1].a_we   = wr_l && cs_wrk;
    pr_i[0].b_addr = {1'b0, hs_address[15:1]};
    pr_i[0].b_d    = hs_data_in;
    pr_i[0].b_we   = hs_write && !hs_address[0];
    pr_i[1].b_addr = {1'b0, hs_address[15:1]};
    pr_i[1].b_d    = hs_data_in;
    pr_i[1].b_we   = hs_write && hs_address[0];
    pr_i[2].a_addr = {7'd0, a[9:1]};
    pr_i[2].a_d    = dout[15:8];
    pr_i[2].a_we   = wr_h && cs_pal;
    pr_i[3].a_addr = {7'd0, a[9:1]};
    pr_i[3].a_d    = dout[7:0];
    pr_i[3].a_we   = wr_l && cs_pal;
    pr_i[2].b_addr = {7'd0, ci};
    pr_i[3].b_addr = {7'd0, ci};
    pr_i[4].a_addr = {5'd0, a[11:1]};
    pr_i[4].a_d    = dout[15:8];
    pr_i[4].a_we   = wr_h && cs_bg;
    pr_i[5].a_addr = {5'd0, a[11:1]};
    pr_i[5].a_d    = dout[7:0];
    pr_i[5].a_we   = wr_l && cs_bg;
    pr_i[5].b_addr = {3'd0, bg_a};
    pr_i[5].b_d    = bg_d;
    pr_i[5].b_we   = bg_we;
    pr_i[6].a_addr = {5'd0, a[11:1]};
    pr_i[6].a_d    = dout[15:8];
    pr_i[6].a_we   = wr_h && cs_fg;
    pr_i[7].a_addr = {5'd0, a[11:1]};
    pr_i[7].a_d    = dout[7:0];
    pr_i[7].a_we   = wr_l && cs_fg;
    pr_i[6].b_addr = {5'b00001, txt_a[10:0]};
    pr_i[6].b_d    = txt_d;
    pr_i[6].b_we   = txt_we && txt_a[12];
    pr_i[7].b_addr = {4'd0, txt_a[11:0]};
    pr_i[7].b_d    = txt_d;
    pr_i[7].b_we   = txt_we && !txt_a[12];
    pr_i[8].a_addr = {7'd0, a[9:1]};
    pr_i[8].a_d    = dout[15:8];
    pr_i[8].a_we   = wr_h && cs_spr;
    pr_i[9].a_addr = {7'd0, a[9:1]};
    pr_i[9].a_d    = dout[7:0];
    pr_i[9].a_we   = wr_l && cs_spr;
    pr_i[9].b_addr = {7'd0, spr_a};
    pr_i[11].a_addr = {5'd0, za[10:0]};
    pr_i[11].a_d    = zdo;
    pr_i[11].a_we   = zwr && za[15:11] == 5'b1000_0;
    pr_i[13].a_addr = {7'd0, lw_a};
    pr_i[13].a_d    = lw_d;
    pr_i[13].a_we   = lw_we;
    pr_i[13].b_addr = {7'd0, lr_a};
    pr_i[13].b_we   = lr_we;
end
assign hs_data_out = hs_address[0] ? pr_o[1].b_q : pr_o[0].b_q;
assign vram_we   = 1'b0;
assign vram_addr = '0;
assign vram_din  = '0;
assign vram_be   = '0;

endmodule
