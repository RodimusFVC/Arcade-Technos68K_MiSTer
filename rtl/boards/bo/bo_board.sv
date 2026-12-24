//============================================================================
//  bo_board - Block Out and Agress (TA-0029)
//  Copyright (C) 2026 Rodimus
//
//  Based on MAME blockout.cpp (Bryan McPhail)
//
//  7 MHz dots, 448 x 272, picture 320 x 240 (lines 10-249). Two 512 x 256 x 8 bitmaps in DDR3 at 1400000 (front) and 1420000
//  (back, seen where front = 0), a 1-bit overlay on top. Line `scan` is fetched into one line buffer while line scan - 1 is
//  shown. RAM pool: 0-3 work RAM (1D4000, then 1F4000), 4 5 overlay (low bytes), 6 7 palette, 11 sound, 12 13 line buffers.
//  208000-21FFFF and the overlay's high bytes: written, never read back; no RAM.
//============================================================================

module bo_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    output logic        ce_pix,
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

    output logic  [1:0] row_req,
    output logic  [1:0][24:0] row_addr,
    input  logic  [1:0] row_gnt,
    input  logic  [1:0] row_rdy,
    input  logic [63:0] row_q,
    output logic        vram_we,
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

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write,

    output ram_pool_pkg::pram_i_t [13:0] pr_i,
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


wire cs_rom = a[23:18] == 6'd0;
wire cs_inp = a[23:4]  == 20'h10000;
wire cs_reg = a[23:4]  == 20'h10001;
wire cs_vid = a[23:18] == 6'b000110;                                     // 180000
wire cs_w1  = a[23:16] == 8'h1D && a[15:14] != 2'd0;                     // 1D4000
wire cs_w2  = a[23:16] == 8'h1F && a[15:14] != 2'd0;                     // 1F4000
wire cs_ovl = a[23:15] == 9'h040;                                        // 200000
wire cs_pal = a[23:11] == 13'h0500 && a[10] != a[9];                     // 280200-2805FF
wire cs_col = a[23:1]  == 23'h140001;                                    // 280002
wire        cs_wrk = cs_w1 || cs_w2;
wire  [1:0] wpg    = a[15:14] - 2'd1;
wire [15:0] wa     = {1'b0, wpg, a[13:1]} + (cs_w2 ? 16'h6000 : 16'h0000);

// ------------------------------------------------------------------ raster
logic [3:0] pph;
logic [8:0] hc, scan, dl;                            // dl = line shown
logic       bank, start;
wire        dot       = pph == 4'd6;
wire        line_tick = dot && hc == 9'd447;
assign ce_pix = dot;
always_ff @(posedge clk) begin
    start <= line_tick;
    pph   <= dot ? 4'd0 : pph + 4'd1;
    if (dot) hc <= hc == 9'd447 ? 9'd0 : hc + 9'd1;
    if (line_tick) begin
        scan <= scan == 9'd271 ? 9'd0 : scan + 9'd1;
        dl   <= scan;
        bank <= !bank;
    end
    if (reset) begin
        pph   <= '0;
        hc    <= '0;
        scan  <= '0;
        dl    <= 9'd271;
        bank  <= 1'b0;
        start <= 1'b0;
    end
end

// ------------------------------------------------------------------ registers
logic        irq5, irq6, cmd_wr;
logic  [7:0] cmd;
logic [11:0] colour;
logic        ovl_split;                              // 100017 bit 0 = 0: reads of the overlay's second half return the first (Agress tests this)
always_ff @(posedge clk) begin
    cmd_wr <= 1'b0;
    if (start && run) begin
        if (scan == 9'd250) irq6 <= 1'b1;
        if (scan == 9'd0)   irq5 <= 1'b1;
    end
    if (cs_reg && wr) case (a[3:1])
        3'd0:    irq6 <= 1'b0;
        3'd1:    irq5 <= 1'b0;
        3'd2:    if (wr_l) begin
            cmd    <= dout[7:0];
            cmd_wr <= 1'b1;
        end
        3'd3:    if (wr_l) ovl_split <= dout[0];
        default: ;
    endcase
    if (cs_col && wr_h) colour[11:8] <= dout[11:8];
    if (cs_col && wr_l) colour[7:0]  <= dout[7:0];
    if (reset) begin
        {irq5, irq6, cmd_wr} <= '0;
        cmd    <= '0;
        colour <= '0;
        ovl_split <= 1'b0;
    end
end

// ------------------------------------------------------------------ bitmap accesses of the CPU
logic        v_ack, v_wait;
logic [15:0] v_q;
wire         v_wr = cs_vid && wr;
wire         v_rd = cs_vid && mem && m68k_0_o.rw;
always_ff @(posedge clk) begin
    vram_we    <= 1'b0;
    row_req[1] <= 1'b0;
    if (!as) v_ack <= 1'b0;
    if (v_wr && !v_ack && !vram_we && !vram_wbusy) begin
        vram_we   <= 1'b1;
        v_ack     <= 1'b1;
        vram_addr <= 25'h1400000 + {7'd0, a[17:3], 3'b000};
        vram_din  <= {4{dout[7:0], dout[15:8]}};
        vram_be   <= {6'd0, wr_l, wr_h} << {a[2:1], 1'b0};
    end
    if (v_rd && !v_ack && !v_wait) begin
        row_req[1]  <= 1'b1;
        row_addr[1] <= 25'h1400000 + {7'd0, a[17:3], 3'b000};
        v_wait      <= 1'b1;
    end
    if (row_rdy[1]) begin
        v_wait <= 1'b0;
        v_ack  <= v_rd;
        v_q    <= {row_q[{a[2:1], 4'd0} +: 8], row_q[{a[2:1], 4'd8} +: 8]};
    end
    if (reset) begin
        v_ack  <= 1'b0;
        v_wait <= 1'b0;
    end
end

logic [15:0] din;
always_comb begin
    din = 16'd0;
    if (cs_rom)      din = prg_q;
    else if (cs_wrk) din = !wa[15] ? {pr_o[0].a_q, pr_o[1].a_q} : {pr_o[2].a_q, pr_o[3].a_q};
    else if (cs_vid) din = v_q;
    else if (cs_ovl) din = {8'd0, a[14] && ovl_split ? pr_o[5].a_q : pr_o[4].a_q};
    else if (cs_pal) din = {pr_o[6].a_q, pr_o[7].a_q};
    else if (cs_inp) case (a[3:1])
        3'd0:    din = {8'd0, in_ports[7:0]};
        3'd1:    din = {8'd0, in_ports[15:8]};
        3'd2:    din = {8'd0, in_ports[39:32]};
        3'd3:    din = {8'd0, in_ports[47:40]};
        3'd4:    din = {8'd0, in_ports[55:48]};
        default: ;
    endcase
end
assign prg_rd = mem && m68k_0_o.rw && cs_rom;
assign prg_a  = {2'd0, a[17:1]};
wire [2:0] level = irq6 ? 3'd6 : irq5 ? 3'd5 : 3'd0;
assign m68k_0_i.d       = {16'd0, din};
assign m68k_0_i.dtack_n = !(mem && (prg_rd ? prg_ok : cs_vid ? v_ack : 1'b1));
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

// ------------------------------------------------------------------ line fetch: 40 rows of each bitmap
wire  [7:0] fy = crt_flip ? 8'd3 - scan[7:0] : scan[7:0];                // 249 + 10 - line
logic [6:0] ask, got;                                                    // bit 0 = bitmap, 6:1 = row
logic       waitg;
logic [3:0] outst, kill;
logic [2:0] wb;
logic [1:0] have, rbw, rbr;
(* ramstyle = "logic" *) logic [63:0] rb [0:1];
wire        rdy = row_rdy[0] && kill == 4'd0;
wire        wr_go = have != 2'd0;
always_ff @(posedge clk) begin
    row_req[0] <= 1'b0;
    outst <= outst + 4'(row_req[0]) - 4'(row_rdy[0]);
    if (row_rdy[0] && kill != 4'd0) kill <= kill - 4'd1;
    if (row_gnt[0]) waitg <= 1'b0;
    if (ask != 7'd80 && !waitg && !row_req[0] && (ask - got) < 7'd2) begin
        row_req[0]  <= 1'b1;
        waitg       <= 1'b1;
        row_addr[0] <= 25'h1400000 + {7'd0, ask[0], fy, ask[6:1], 3'b000};
        ask         <= ask + 7'd1;
    end
    if (rdy) begin
        rb[rbw[0]] <= row_q;
        rbw        <= rbw + 2'd1;
    end
    have <= have + 2'(rdy) - 2'(wr_go && wb == 3'd7);
    if (wr_go) begin
        wb <= wb + 3'd1;
        if (wb == 3'd7) begin
            rbr <= rbr + 2'd1;
            got <= got + 7'd1;
        end
    end
    if (start || reset) begin
        kill <= outst + 4'(row_req[0]) - 4'(row_rdy[0]);
        ask  <= '0;
        got  <= '0;
        {wb, have, rbw, rbr} <= '0;
        row_req[0] <= 1'b0;
        if (!waitg) waitg <= 1'b0;
    end
    if (reset) begin
        ask   <= 7'd80;
        waitg <= 1'b0;
        outst <= '0;
        kill  <= '0;
    end
end

// ------------------------------------------------------------------ picture
function automatic logic [7:0] dac(input logic [3:0] n);
    dac = (n[0] ? 8'h0E : 8'd0) + (n[1] ? 8'h1F : 8'd0) + (n[2] ? 8'h43 : 8'd0) + (n[3] ? 8'h8F : 8'd0);
endfunction

wire  [8:0] dx = crt_flip ? 9'd319 - hc : hc;
wire  [7:0] dy = crt_flip ? 8'd3 - dl[7:0] : dl[7:0];
logic [8:0] ci;
logic       ov, ovs;
wire  [7:0] ovq = ovs ? pr_o[5].b_q : pr_o[4].b_q;
wire [11:0] pc  = ov ? colour : {pr_o[6].b_q[3:0], pr_o[7].b_q};
always_ff @(posedge clk) begin
    ovs <= dy[7];
    if (pph == 4'd2) begin
        ci <= pr_o[12].b_q != 8'd0 ? {1'b0, pr_o[12].b_q} : {1'b1, pr_o[13].b_q};
        ov <= ovq[~dx[2:0]];
    end
    if (pph == 4'd5) begin
        video_r <= dac(pc[3:0]);
        video_g <= dac(pc[7:4]);
        video_b <= dac(pc[11:8]);
    end
end

wire [8:0] hs_at = 9'd364 + {{5{h_adj[3]}}, h_adj};
wire [8:0] vs_at = 9'd260 + {{5{v_adj[3]}}, v_adj};
always_ff @(posedge clk) if (pph == 4'd5) begin
    video_hblank <= hc >= 9'd320;
    video_vblank <= dl < 9'd10 || dl >= 9'd250;
    video_hs     <= hc >= hs_at && hc < hs_at + 9'd33;
    if (hc == hs_at) video_vs <= dl >= vs_at && dl < vs_at + 9'd3;
end

// ------------------------------------------------------------------ sound
logic [12:0] snd_a;
logic  [7:0] snd_d;
logic        snd_we;
tk_sound snd
(
    .clk(clk), .reset(reset), .ce_fm(ce_fm), .ce_oki(ce_oki),
    .low_map(1'b1), .mono(1'b0), .a17_inv(1'b0), .fm_vol(8'd154), .oki_vol(8'd128),
    .cmd_wr(cmd_wr), .cmd(cmd),
    .z80_i(z80_0_i), .z80_o(z80_0_o), .ym_i(ym2151_0_i), .ym_o(ym2151_0_o), .oki_i(okim6295_0_i), .oki_o(okim6295_0_o),
    .rom_a(rom0_a), .rom_d(rom0_d), .byte_en(byte_en), .byte_addr(byte_addr), .byte_q(byte_q), .byte_rdy(byte_rdy),
    .ram_a(snd_a), .ram_d(snd_d), .ram_we(snd_we), .ram_q(pr_o[11].a_q),
    .audio_l(audio_l), .audio_r(audio_r)
);

// ------------------------------------------------------------------ RAM pool
always_comb begin
    pr_i = '0;
    pr_i[0].a_addr = {1'b0, wa[14:0]};
    pr_i[0].a_d    = dout[15:8];
    pr_i[0].a_we   = wr_h && cs_wrk && !wa[15];
    pr_i[1].a_addr = {1'b0, wa[14:0]};
    pr_i[1].a_d    = dout[7:0];
    pr_i[1].a_we   = wr_l && cs_wrk && !wa[15];
    pr_i[0].b_addr = {1'b0, hs_address[15:1]};
    pr_i[0].b_d    = hs_data_in;
    pr_i[0].b_we   = hs_write && !hs_address[0];
    pr_i[1].b_addr = {1'b0, hs_address[15:1]};
    pr_i[1].b_d    = hs_data_in;
    pr_i[1].b_we   = hs_write && hs_address[0];
    pr_i[2].a_addr = {2'd0, wa[13:0]};
    pr_i[2].a_d    = dout[15:8];
    pr_i[2].a_we   = wr_h && cs_wrk && wa[15];
    pr_i[3].a_addr = {2'd0, wa[13:0]};
    pr_i[3].a_d    = dout[7:0];
    pr_i[3].a_we   = wr_l && cs_wrk && wa[15];
    pr_i[4].a_addr = {3'd0, a[13:1]};
    pr_i[4].a_d    = dout[7:0];
    pr_i[4].a_we   = wr_l && cs_ovl && !a[14];
    pr_i[4].b_addr = {3'd0, dy[6:0], dx[8:3]};
    pr_i[5].a_addr = {3'd0, a[13:1]};
    pr_i[5].a_d    = dout[7:0];
    pr_i[5].a_we   = wr_l && cs_ovl && a[14];
    pr_i[5].b_addr = {3'd0, dy[6:0], dx[8:3]};
    pr_i[6].a_addr = {7'd0, ~a[9], a[8:1]};
    pr_i[6].a_d    = dout[15:8];
    pr_i[6].a_we   = wr_h && cs_pal;
    pr_i[6].b_addr = {7'd0, ci};
    pr_i[7].a_addr = {7'd0, ~a[9], a[8:1]};
    pr_i[7].a_d    = dout[7:0];
    pr_i[7].a_we   = wr_l && cs_pal;
    pr_i[7].b_addr = {7'd0, ci};
    pr_i[11].a_addr = {3'd0, snd_a};
    pr_i[11].a_d    = snd_d;
    pr_i[11].a_we   = snd_we;
    pr_i[12].a_addr = {6'd0, bank, got[6:1], wb};
    pr_i[12].a_d    = rb[rbr[0]][{wb, 3'b000} +: 8];
    pr_i[12].a_we   = wr_go && !got[0];
    pr_i[12].b_addr = {6'd0, !bank, dx};
    pr_i[13].a_addr = {6'd0, bank, got[6:1], wb};
    pr_i[13].a_d    = rb[rbr[0]][{wb, 3'b000} +: 8];
    pr_i[13].a_we   = wr_go && got[0];
    pr_i[13].b_addr = {6'd0, !bank, dx};
end
assign hs_data_out = hs_address[0] ? pr_o[1].b_q : pr_o[0].b_q;

endmodule
