//============================================================================
//  sf_board - Shadow Force (TA-0032)
//  Copyright (C) 2026 Rodimus
//
//  Based on MAME shadfrce.cpp (Bryan McPhail, David Haywood)
//
//  Picture: tk_video in the dispatcher.
//============================================================================

module sf_board
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,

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

wire cs_rom = a[23:20] == 4'd0;
wire cs_map = a[23:14] == 10'h040;                   // 100000
wire cs_txt = a[23:13] == 11'h0A0;                   // 140000
wire cs_spr = a[23:13] == 11'h0A1;                   // 142000
wire cs_pal = a[23:15] == 9'h030;                    // 180000
wire cs_scr = a[23:4]  == 20'h1C000;
wire cs_reg = a[23:6]  == 18'h7400;                  // 1D0000
wire cs_wrk = a[23:16] == 8'h1F;
wire [13:0] pal_a = a[14:1];
wire [11:0] spr_a = a[12:1];

logic [8:0] sx0, sy0, sx1, sy1, rline;
logic [7:0] brt, cmd;
logic [3:0] ctl;                                     // 0 interrupts, 2 raster interrupt, 3 picture
logic       flip, cmd_wr, copy, vb, irq1, irq2, irq3;
always_ff @(posedge clk) begin
    cmd_wr <= 1'b0;
    copy   <= 1'b0;
    if (vid_o.line_start && run) begin
        if (ctl[2] && vid_o.scan == rline) begin
            irq1  <= 1'b1;
            rline <= rline == 9'd239 ? 9'd0 : rline + 9'd1;
        end
        if (ctl[0] && vid_o.scan[3:0] == 4'd0) irq2 <= 1'b1;
        if (ctl[0] && vid_o.scan == 9'd248) irq3 <= 1'b1;
        if (vid_o.scan == 9'd248) copy <= 1'b1;
        if (vid_o.scan == 9'd248) vb <= 1'b1;
        if (vid_o.scan == 9'd0)   vb <= 1'b0;
    end
    if (cs_scr && wr_l) case (a[3:1])
        3'd0:    sx0[7:0] <= dout[7:0];
        3'd1:    sy0[7:0] <= dout[7:0];
        3'd2:    sx1[7:0] <= dout[7:0];
        3'd3:    sy1[7:0] <= dout[7:0];
        3'd5:    flip     <= dout[0];
        default: ;
    endcase
    if (cs_scr && wr_h) case (a[3:1])
        3'd0:    sx0[8] <= dout[8];
        3'd1:    sy0[8] <= dout[8];
        3'd2:    sx1[8] <= dout[8];
        3'd3:    sy1[8] <= dout[8];
        default: ;
    endcase
    if (cs_reg && wr) case (a[5:1])
        5'd0:    irq3 <= 1'b0;
        5'd1:    irq2 <= 1'b0;
        5'd2:    irq1 <= 1'b0;
        5'd3:    if (wr_l) ctl <= dout[3:0];
        5'd4:    rline <= dout[8:0];
        5'd6: begin
            if (wr_h) begin
                cmd    <= dout[15:8];
                cmd_wr <= 1'b1;
            end
            if (wr_l) brt <= dout[7:0];
        end
        default: ;
    endcase
    if (reset) begin
        {sx0, sy0, sx1, sy1, rline, ctl, cmd} <= '0;
        {flip, cmd_wr, copy, vb, irq1, irq2, irq3} <= '0;
        brt <= 8'hFF;
    end
end

wire [7:0] p1  = in_ports[7:0];
wire [7:0] p2  = in_ports[15:8];
wire [7:0] ext = in_ports[31:24];
wire [7:0] sys = in_ports[39:32];
wire [7:0] sw1 = in_ports[47:40];
wire [7:0] sw2 = in_ports[55:48];
logic [15:0] din;
always_comb begin
    din = 16'd0;
    if (cs_rom)      din = prg_q;
    else if (cs_wrk) din = {pr_o[0].a_q, pr_o[1].a_q};
    else if (cs_map) din = {pr_o[4].a_q, pr_o[5].a_q};
    else if (cs_txt) din = {pr_o[6].a_q, pr_o[7].a_q};
    else if (cs_spr) din = {pr_o[8].a_q, pr_o[9].a_q};
    else if (cs_pal) din = {pr_o[2].a_q, pr_o[3].a_q};
    else if (cs_reg && a[5]) case (a[2:1])
        2'd0:    din = {2'b00, sw2[7:6], sys[3:0], p1};
        2'd1:    din = {2'b00, sw2[5:0], p2};
        2'd2:    din = {2'b00, sw1[5:0], ext};
        default: din = {5'b00111, vb, sw1[7:6], 8'hFF};
    endcase
end
assign prg_rd = mem && m68k_0_o.rw && cs_rom;
assign prg_a  = a[19:1];
wire [2:0] level = irq3 ? 3'd3 : irq2 ? 3'd2 : irq1 ? 3'd1 : 3'd0;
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

always_comb begin
    vid_i          = '0;
    vid_i.sf       = 1'b1;
    vid_i.text     = 1'b1;
    vid_i.big      = 1'b1;
    vid_i.top_f    = 1'b1;
    vid_i.rgb555   = 1'b1;
    vid_i.flip     = flip ^ crt_flip;
    vid_i.spr_copy = copy;
    vid_i.brt      = ctl[3] ? brt : 8'd0;
    vid_i.sxa      = sx0;
    vid_i.sya      = sy0;
    vid_i.sxb      = sx1;
    vid_i.syb      = sy1;
end

// ------------------------------------------------------------------ sound
logic [12:0] snd_a;
logic  [7:0] snd_d;
logic        snd_we;
tk_sound snd
(
    .clk(clk), .reset(reset), .ce_fm(ce_fm), .ce_oki(ce_oki),
    .low_map(1'b0), .mono(1'b0), .a17_inv(1'b0), .fm_vol(8'd128), .oki_vol(8'd128),
    .cmd_wr(cmd_wr), .cmd(cmd),
    .z80_i(z80_0_i), .z80_o(z80_0_o), .ym_i(ym2151_0_i), .ym_o(ym2151_0_o), .oki_i(okim6295_0_i), .oki_o(okim6295_0_o),
    .rom_a(rom0_a), .rom_d(rom0_d), .byte_en(byte_en), .byte_addr(byte_addr), .byte_q(byte_q), .byte_rdy(byte_rdy),
    .ram_a(snd_a), .ram_d(snd_d), .ram_we(snd_we), .ram_q(pr_o[11].a_q),
    .audio_l(audio_l), .audio_r(audio_r)
);

// ------------------------------------------------------------------ RAM pool
always_comb begin
    pr_i = '0;
    pr_i[0].a_addr = {1'b0, a[15:1]};
    pr_i[0].a_d    = dout[15:8];
    pr_i[0].a_we   = wr_h && cs_wrk;
    pr_i[1].a_addr = {1'b0, a[15:1]};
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
    pr_i[6].a_d    = dout[15:8];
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
