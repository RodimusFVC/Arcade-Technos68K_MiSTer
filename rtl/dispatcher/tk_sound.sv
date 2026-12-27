//============================================================================
//  tk_sound - Z80, YM2151 and MSM6295 wiring of the dd and sf boards
//  Copyright (C) 2026 Rodimus
//============================================================================
module tk_sound
(
    input  logic        clk,
    input  logic        reset,
    input  logic        ce_fm, ce_oki,
    input  logic        plus,                        // WrestleFest Plus: music pages at 8000-BFFF, 4-bit ADPCM bank
    output logic        zpg_en,
    output logic [16:0] zpg_a,
    input  logic  [7:0] zpg_q,
    input  logic        zpg_ok,
    output logic  [3:0] oki_bank,
    input  logic signed [19:0] ext,                  // a second ADPCM chip, mixed like the first
    input  logic        low_map,
    input  logic        mono,
    input  logic        a17_inv,                     // ADPCM ROM halves swapped on the board
    input  logic  [7:0] fm_vol, oki_vol,             // 256 = 1.0

    input  logic        cmd_wr,
    input  logic  [7:0] cmd,

    output chip_pool_pkg::z80_i_t      z80_i,
    input  chip_pool_pkg::z80_o_t      z80_o,
    output chip_pool_pkg::ym2151_i_t   ym_i,
    input  chip_pool_pkg::ym2151_o_t   ym_o,
    output chip_pool_pkg::okim6295_i_t oki_i,
    input  chip_pool_pkg::okim6295_o_t oki_o,

    output logic [15:0] rom_a,
    input  logic  [7:0] rom_d,
    output logic        byte_en,
    output logic [24:0] byte_addr,
    input  logic  [7:0] byte_q,
    input  logic        byte_rdy,
    output logic [12:0] ram_a,
    output logic  [7:0] ram_d,
    output logic        ram_we,
    input  logic  [7:0] ram_q,

    output logic signed [15:0] audio_l, audio_r
);

wire [15:0] za   = z80_o.a;
wire        zmem = !z80_o.mreq_n && z80_o.rfsh_n;
wire        zwr  = zmem && !z80_o.wr_n;
wire        zrd  = zmem && !z80_o.rd_n;
wire        hi   = low_map ? za[15:14] == 2'b10 : za[15:14] == 2'b11;
wire  [2:0] sel  = za[13:11];
wire        c_ram  = hi && sel == 3'd0;
wire        c_ym   = hi && sel == 3'd1;
wire        c_oki  = hi && sel == 3'd3;
wire        c_cmd  = hi && sel == 3'd4;
wire        c_bank = hi && sel == 3'd5 && !low_map;
wire        c_ram2 = hi && sel[2:1] == 2'd3 && !low_map;
logic [7:0] latch;
logic       nmi, bank, zwr_q;
logic [2:0] bank_hi, page;
wire        paged = plus && za[15:14] == 2'b10 && page != 3'd0;
always_ff @(posedge clk) begin
    zwr_q <= zwr;
    if (zrd && c_cmd) nmi <= 1'b0;
    if (cmd_wr) begin
        latch <= cmd;
        nmi   <= 1'b1;
    end
    if (zwr && c_bank) bank <= z80_o.dout[0];
    if (zwr && plus && hi && sel == 3'd6) bank_hi <= z80_o.dout[2:0];
    if (zwr && plus && hi && sel == 3'd7) page    <= z80_o.dout[2:0];
    if (reset) begin
        latch <= '0;
        nmi   <= 1'b0;
        bank  <= 1'b0;
        bank_hi <= '0;
        page    <= '0;
    end
end
assign oki_bank = {bank_hi, bank};
assign zpg_en   = paged && zrd;
assign zpg_a    = {page, za[13:0]};
assign rom_a       = za;
assign ram_a       = {c_ram2, za[11] & c_ram2, za[10:0]};
assign ram_d       = z80_o.dout;
assign ram_we      = zwr && (c_ram || c_ram2);
assign z80_i.ce    = ce_fm && !(zpg_en && !zpg_ok);
assign z80_i.nmi_n = !nmi;
assign z80_i.int_n = ym_o.irq_n;
assign z80_i.di    = paged ? zpg_q : !hi ? rom_d : c_ram || c_ram2 ? ram_q : c_ym ? ym_o.dout : c_oki ? oki_o.dout : c_cmd ? latch : 8'hFF;

assign ym_i.rst  = reset;
assign ym_i.ce   = ce_fm;
assign ym_i.cs_n = !(zwr && c_ym);
assign ym_i.we_n = !(zwr && c_ym);
assign ym_i.rd_n = 1'b1;
assign ym_i.a0   = za[0];
assign ym_i.din  = z80_o.dout;
assign ym_i.ic_n = 1'b1;

assign oki_i.reset    = reset;
assign oki_i.cen      = ce_oki;
assign oki_i.pin7     = 1'b1;
assign oki_i.vrst     = 1'b0;
assign oki_i.wr       = zwr && !zwr_q && c_oki;
assign oki_i.din      = z80_o.dout;
assign oki_i.rom_data = byte_q;
assign oki_i.rom_ok   = byte_rdy;
assign byte_en        = oki_o.rom_rd;
assign byte_addr      = 25'h0140000 + {6'd0, bank, oki_o.rom_addr[17] ^ a17_inv, oki_o.rom_addr[16:0]};

wire signed [16:0] both = {ym_o.left[15], ym_o.left} + {ym_o.right[15], ym_o.right};
wire signed [16:0] fm_l = mono ? both : {ym_o.left[15], ym_o.left};
wire signed [16:0] fm_r = mono ? both : {ym_o.right[15], ym_o.right};
wire signed [25:0] fl   = fm_l * $signed({1'b0, fm_vol});
wire signed [25:0] fr   = fm_r * $signed({1'b0, fm_vol});
wire signed [20:0] okx  = {oki_o.sample[19], oki_o.sample} + {ext[19], ext};
wire signed [29:0] ok   = okx * $signed({1'b0, oki_vol});
logic signed [20:0] ml, mr;
always_ff @(posedge clk) begin
    ml <= {{3{fl[25]}}, fl[25:8]} + ok[29:9];
    mr <= {{3{fr[25]}}, fr[25:8]} + ok[29:9];
    audio_l <= ml > 21'sd32767 ? 16'sd32767 : ml < -21'sd32768 ? -16'sd32768 : ml[15:0];
    audio_r <= mr > 21'sd32767 ? 16'sd32767 : mr < -21'sd32768 ? -16'sd32768 : mr[15:0];
end

endmodule
