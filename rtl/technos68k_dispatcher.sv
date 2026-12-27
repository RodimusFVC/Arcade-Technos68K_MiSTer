//============================================================================
//  technos68k_dispatcher - Technos68K shared pools and board select
//  Copyright (C) 2026 Rodimus
//============================================================================

module technos68k_dispatcher
(
    input  logic        clk,
    input  logic        reset,
    input  logic        pause,
    input  logic  [7:0] variant,
    input  logic  [7:0] core_byte,
    input  logic  [7:0] game_flags2,
    input  logic        wide_en,
    output logic        ce_pix,

    input  logic [63:0] in_ports,

    input  logic [24:0] ioctl_addr,
    input  logic  [7:0] ioctl_dout,
    input  logic        ioctl_wr0,

    output logic        ddr_row_req,
    output logic [28:0] ddr_row_addr,
    input  logic [63:0] ddr_row_q,
    input  logic        ddr_row_rdy,
    output logic        ddr_byte_en,
    output logic [28:0] ddr_byte_addr,
    input  logic  [7:0] ddr_byte_q,
    input  logic        ddr_byte_rdy,
    output logic        ddr_ram_we,
    output logic [28:0] ddr_ram_addr,
    output logic [63:0] ddr_ram_din,
    output logic  [7:0] ddr_ram_be,
    input  logic        ddr_ram_wbusy,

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
    input  logic        hs_write
);

localparam int ROM_AW      = 16;
localparam int GFX_CLIENTS = 5;
localparam int ROW_INFL    = 8;
localparam int CACHE_IW    = 11;
localparam int BRD_BLOCKS  = 14;
localparam int RAM_BLOCKS  = 29;
localparam int PX_BLOCKS   = 9;

wire is_tc = variant == 8'd0;
wire is_ws = variant == 8'd1 || variant == 8'd2;
wire is_pl = variant == 8'd11;
wire is_dd = (variant >= 8'd3 && variant <= 8'd7) || is_pl;
wire is_bo = variant == 8'd8 || variant == 8'd9;
wire is_sf = variant == 8'd10;
wire is_wf = variant == 8'd6 || variant == 8'd7 || is_pl;
wire is_tk = is_dd || is_sf;

function automatic chip_pool_pkg::m68k_i_t m68k_idle();
    m68k_idle         = '0;
    m68k_idle.dtack_n = 1'b1;
    m68k_idle.dsack_n = 2'b11;
    m68k_idle.sterm_n = 1'b1;
    m68k_idle.berr_n  = 1'b1;
    m68k_idle.vpa_n   = 1'b1;
    m68k_idle.avec_n  = 1'b1;
    m68k_idle.cdis_n  = 1'b1;
    m68k_idle.ipl_n   = 3'b111;
    m68k_idle.br_n    = 1'b1;
    m68k_idle.bgack_n = 1'b1;
endfunction

function automatic chip_pool_pkg::ym2151_i_t ym2151_idle();
    ym2151_idle      = '0;
    ym2151_idle.rst  = 1'b1;
    ym2151_idle.cs_n = 1'b1;
    ym2151_idle.we_n = 1'b1;
    ym2151_idle.rd_n = 1'b1;
    ym2151_idle.ic_n = 1'b1;
endfunction

function automatic chip_pool_pkg::ym2203sv_i_t ym2203_idle();
    ym2203_idle      = '0;
    ym2203_idle.rst  = 1'b1;
    ym2203_idle.ic_n = 1'b1;
    ym2203_idle.cs_n = 1'b1;
    ym2203_idle.we_n = 1'b1;
    ym2203_idle.rd_n = 1'b1;
endfunction

function automatic chip_pool_pkg::z80_i_t z80_idle();
    z80_idle       = '0;
    z80_idle.int_n = 1'b1;
    z80_idle.nmi_n = 1'b1;
endfunction

function automatic chip_pool_pkg::okim6295_i_t oki_idle();
    oki_idle       = '0;
    oki_idle.reset = 1'b1;
endfunction

/////////////////////////////  Board buses  /////////////////////////////

chip_pool_pkg::m68k_i_t ws_m68k_0_i;
chip_pool_pkg::z80_i_t ws_z80_0_i;
chip_pool_pkg::ym2151_i_t ws_ym2151_0_i;
chip_pool_pkg::ym2203sv_i_t ws_ym2203_0_i;
chip_pool_pkg::ym2203sv_i_t ws_ym2203_1_i;
chip_pool_pkg::okim6295_i_t ws_okim6295_0_i;
logic [ROM_AW-1:0] ws_rom0_a;
logic ws_prg_rd;
logic [19:1] ws_prg_a;
logic [3:0] ws_row_req;
logic [3:0][24:0] ws_row_addr;
logic ws_byte_en;
logic [24:0] ws_byte_addr;
logic ws_vram_we;
logic [24:0] ws_vram_addr;
logic [63:0] ws_vram_din;
logic [7:0] ws_vram_be;
ram_pool_pkg::pram_i_t [BRD_BLOCKS-1:0] ws_pr_i;
logic ws_ce;
logic  [7:0] ws_r;
logic  [7:0] ws_g;
logic  [7:0] ws_b;
logic ws_hs;
logic ws_vs;
logic ws_hb;
logic ws_vb;
logic signed [15:0] ws_al;
logic signed [15:0] ws_ar;
logic  [7:0] ws_hs_d;

chip_pool_pkg::m68k_i_t dd_m68k_0_i;
chip_pool_pkg::z80_i_t dd_z80_0_i;
chip_pool_pkg::ym2151_i_t dd_ym2151_0_i;
chip_pool_pkg::okim6295_i_t dd_okim6295_0_i;
chip_pool_pkg::okim6295_i_t dd_okim6295_1_i;
logic [ROM_AW-1:0] dd_rom0_a;
logic dd_rom0_we;
logic [ROM_AW-1:0] dd_rom0_wa;
logic  [7:0] dd_rom0_wd;
logic dd_prg_rd;
logic [19:1] dd_prg_a;
logic dd_byte_en;
logic [28:0] dd_byte_addr;
logic [2:0] dd_row_req;
logic [2:0][28:0] dd_row_addr;
logic dd_vram_we;
logic [28:0] dd_vram_addr;
logic [63:0] dd_vram_din;
logic [7:0] dd_vram_be;
ram_pool_pkg::pram_i_t [PX_BLOCKS-1:0] dd_px_i;
ram_pool_pkg::pram_i_t dd_pc_i;
ram_pool_pkg::pram_i_t [BRD_BLOCKS-1:0] dd_pr_i;
logic signed [15:0] dd_al;
logic signed [15:0] dd_ar;
logic  [7:0] dd_hs_d;

chip_pool_pkg::m68k_i_t bo_m68k_0_i;
chip_pool_pkg::z80_i_t bo_z80_0_i;
chip_pool_pkg::ym2151_i_t bo_ym2151_0_i;
chip_pool_pkg::okim6295_i_t bo_okim6295_0_i;
logic [ROM_AW-1:0] bo_rom0_a;
logic bo_prg_rd;
logic [19:1] bo_prg_a;
logic [1:0] bo_row_req;
logic [1:0][24:0] bo_row_addr;
logic bo_byte_en;
logic [24:0] bo_byte_addr;
logic bo_vram_we;
logic [24:0] bo_vram_addr;
logic [63:0] bo_vram_din;
logic [7:0] bo_vram_be;
ram_pool_pkg::pram_i_t [BRD_BLOCKS-1:0] bo_pr_i;
logic bo_ce;
logic  [7:0] bo_r;
logic  [7:0] bo_g;
logic  [7:0] bo_b;
logic bo_hs;
logic bo_vs;
logic bo_hb;
logic bo_vb;
logic signed [15:0] bo_al;
logic signed [15:0] bo_ar;
logic  [7:0] bo_hs_d;

chip_pool_pkg::m68k_i_t sf_m68k_0_i;
chip_pool_pkg::z80_i_t sf_z80_0_i;
chip_pool_pkg::ym2151_i_t sf_ym2151_0_i;
chip_pool_pkg::okim6295_i_t sf_okim6295_0_i;
logic [ROM_AW-1:0] sf_rom0_a;
logic sf_prg_rd;
logic [19:1] sf_prg_a;
logic sf_byte_en;
logic [24:0] sf_byte_addr;
ram_pool_pkg::pram_i_t [BRD_BLOCKS-1:0] sf_pr_i;
logic signed [15:0] sf_al;
logic signed [15:0] sf_ar;
logic  [7:0] sf_hs_d;

tk_pkg::vid_i_t dd_vid_i, sf_vid_i;
tk_pkg::vid_o_t tk_vid_o;
logic  [1:0]       tk_rr_req;
logic  [1:0][28:0] tk_rr_addr;
logic        tk_ce, tk_hs, tk_vs, tk_hb, tk_vb;
logic  [7:0] tk_r, tk_g, tk_b;

/////////////////////////////  Clock enables  /////////////////////////////

//   68000 phases 20 / 24 / 28 MHz (ws dd bo / wf / sf), 36 MHz for WrestleFest Plus (an 18 MHz 68000), FM + Z80 3.579545 MHz, ADPCM 1.056 MHz (sf 1.6869 MHz)
logic [1:0] cen_cpu, cen_fm_w, cen_oki_w;
logic [9:0] cpu_n, cpu_m, fm_n, fm_m, oki_n, oki_m;

assign cpu_n = is_ws ? 10'd5 : is_pl ? 10'd36 : is_wf ? 10'd24 : is_sf ? 10'd4 : 10'd20;
assign cpu_m = is_ws ? 10'd12 : is_sf ? 10'd7 : 10'd49;
assign fm_n  = is_ws ? 10'd61 : 10'd45;
assign fm_m  = is_ws ? 10'd818 : 10'd616;
assign oki_n = is_ws ? 10'd11 : is_sf ? 10'd21 : 10'd5;
assign oki_m = is_ws ? 10'd500 : is_sf ? 10'd610 : 10'd232;

frac_cen #(.W(2)) cen_68k (.clk(clk), .n(cpu_n), .m(cpu_m), .cen(cen_cpu));
frac_cen #(.W(2)) cen_snd (.clk(clk), .n(fm_n), .m(fm_m), .cen(cen_fm_w));
frac_cen #(.W(2)) cen_adp (.clk(clk), .n(oki_n), .m(oki_m), .cen(cen_oki_w));

wire run    = ~pause;
wire ce_p   = cen_cpu[1] & run;
wire ce_n   = cen_cpu[0] & ~cen_cpu[1] & run;
wire ce_fm  = cen_fm_w[0] & run;
wire ce_oki = cen_oki_w[0] & run;

/////////////////////////////  Shared CPU / sound chip pool  /////////////////////////////

//   m68k_0       main CPU: ws dd bo sf
chip_pool_pkg::m68k_i_t m68k_0_i;
chip_pool_pkg::m68k_o_t m68k_0_o;
assign m68k_0_i = is_ws ? ws_m68k_0_i : is_dd ? dd_m68k_0_i : is_bo ? bo_m68k_0_i : is_sf ? sf_m68k_0_i : m68k_idle();
m68ksv_fleet #(.CPU(68000), .RES(1)) m68k_0 (.clk(clk), .cen_p(ce_p), .cen_n(ce_n), .i(m68k_0_i), .o(m68k_0_o));

//   z80_0        sound CPU: ws dd bo sf
chip_pool_pkg::z80_i_t z80_0_i;
chip_pool_pkg::z80_o_t z80_0_o;
assign z80_0_i = is_ws ? ws_z80_0_i : is_dd ? dd_z80_0_i : is_bo ? bo_z80_0_i : is_sf ? sf_z80_0_i : z80_idle();
t80sv_z80 z80_0 (.clk(clk), .reset_n(~(reset | is_tc)), .i(z80_0_i), .o(z80_0_o));

//   ym2151_0     ws (variant 1) dd bo sf
chip_pool_pkg::ym2151_i_t ym2151_0_i;
chip_pool_pkg::ym2151_o_t ym2151_0_o;
assign ym2151_0_i = is_ws ? ws_ym2151_0_i : is_dd ? dd_ym2151_0_i : is_bo ? bo_ym2151_0_i : is_sf ? sf_ym2151_0_i : ym2151_idle();
ym2151sv_fleet ym2151_0 (.clk(clk), .i(ym2151_0_i), .o(ym2151_0_o));

//   ym2203_0/1   ws (variant 2)
chip_pool_pkg::ym2203sv_i_t ym2203_0_i, ym2203_1_i;
chip_pool_pkg::ym2203sv_o_t ym2203_0_o, ym2203_1_o;
assign ym2203_0_i = is_ws ? ws_ym2203_0_i : ym2203_idle();
assign ym2203_1_i = is_ws ? ws_ym2203_1_i : ym2203_idle();
ym2203sv_fleet ym2203_0 (.clk(clk), .i(ym2203_0_i), .o(ym2203_0_o));
ym2203sv_fleet ym2203_1 (.clk(clk), .i(ym2203_1_i), .o(ym2203_1_o));

//   okim6295_0   ws dd bo sf
chip_pool_pkg::okim6295_i_t okim6295_0_i;
chip_pool_pkg::okim6295_o_t okim6295_0_o;
assign okim6295_0_i = is_ws ? ws_okim6295_0_i : is_dd ? dd_okim6295_0_i : is_bo ? bo_okim6295_0_i : is_sf ? sf_okim6295_0_i : oki_idle();
wire  [7:0] oki_dout;
wire        oki_idle_q, oki_rom_rd, oki_sample_ce;
wire [17:0] oki_rom_addr;
wire signed [19:0] oki_sample;
okim6295 okim6295_0
(
    .clk(clk), .reset(okim6295_0_i.reset), .cen(okim6295_0_i.cen), .pin7(okim6295_0_i.pin7), .vrst(okim6295_0_i.vrst),
    .wr(okim6295_0_i.wr), .din(okim6295_0_i.din), .dout(oki_dout), .idle(oki_idle_q),
    .rom_addr(oki_rom_addr), .rom_rd(oki_rom_rd), .rom_data(okim6295_0_i.rom_data), .rom_ok(okim6295_0_i.rom_ok),
    .sample(oki_sample), .sample_ce(oki_sample_ce)
);
assign okim6295_0_o.dout      = oki_dout;
assign okim6295_0_o.idle      = oki_idle_q;
assign okim6295_0_o.rom_addr  = oki_rom_addr;
assign okim6295_0_o.rom_rd    = oki_rom_rd;
assign okim6295_0_o.sample    = oki_sample;
assign okim6295_0_o.sample_ce = oki_sample_ce;

//   okim6295_1   dd (variant 11: the WrestleFest Plus voice chip)
chip_pool_pkg::okim6295_i_t okim6295_1_i;
chip_pool_pkg::okim6295_o_t okim6295_1_o;
assign okim6295_1_i = is_pl ? dd_okim6295_1_i : oki_idle();
wire  [7:0] oki1_dout;
wire        oki1_idle_q, oki1_rom_rd, oki1_sample_ce;
wire [17:0] oki1_rom_addr;
wire signed [19:0] oki1_sample;
okim6295 okim6295_1
(
    .clk(clk), .reset(okim6295_1_i.reset), .cen(okim6295_1_i.cen), .pin7(okim6295_1_i.pin7), .vrst(okim6295_1_i.vrst),
    .wr(okim6295_1_i.wr), .din(okim6295_1_i.din), .dout(oki1_dout), .idle(oki1_idle_q),
    .rom_addr(oki1_rom_addr), .rom_rd(oki1_rom_rd), .rom_data(okim6295_1_i.rom_data), .rom_ok(okim6295_1_i.rom_ok),
    .sample(oki1_sample), .sample_ce(oki1_sample_ce)
);
assign okim6295_1_o.dout      = oki1_dout;
assign okim6295_1_o.idle      = oki1_idle_q;
assign okim6295_1_o.rom_addr  = oki1_rom_addr;
assign okim6295_1_o.rom_rd    = oki1_rom_rd;
assign okim6295_1_o.sample    = oki1_sample;
assign okim6295_1_o.sample_ce = oki1_sample_ce;

/////////////////////////////  Shared ROM blocks  /////////////////////////////

//   index-0 image      block RAM: 100000-10FFFF Z80 program (rom0); DDR3: the whole image
//   000000 / 080000    68000 program, even / odd bytes (prg_rd / prg_a / prg_q / prg_ok through the row cache)
//   120000 140000      8x8 text tiles, ADPCM samples (byte port)
//   200000 800000      16x16 tiles, sprites (row clients 0-3)
//   1400000            bo video RAM, 256K (row clients + vram_* write port)
logic [ROM_AW-1:0] rom0_a;
logic  [7:0] rom0_d;

assign rom0_a = is_ws ? ws_rom0_a : is_dd ? dd_rom0_a : is_bo ? bo_rom0_a : is_sf ? sf_rom0_a : '0;

wire rom0_ld = ioctl_wr0 && ioctl_addr[24:16] == 9'h010;
dpram_dc #(.widthad_a(ROM_AW)) rom
(
    .clock_a(clk), .address_a(rom0_ld ? ioctl_addr[ROM_AW-1:0] : dd_rom0_wa), .data_a(rom0_ld ? ioctl_dout : dd_rom0_wd),
    .wren_a(rom0_ld || (is_pl && dd_rom0_we)),
    .q_a(),
    .clock_b(clk), .address_b(rom0_a), .data_b(8'd0), .wren_b(1'b0),
    .q_b(rom0_d)
);

logic        prg_rd, prg_ok;
logic [19:1] prg_a;
logic [15:0] prg_q;
assign prg_rd = is_ws ? ws_prg_rd : is_dd ? dd_prg_rd : is_bo ? bo_prg_rd : is_sf ? sf_prg_rd : 1'b0;
assign prg_a  = is_ws ? ws_prg_a : is_dd ? dd_prg_a : is_bo ? bo_prg_a : is_sf ? sf_prg_a : '0;

//   row clients: 0 program cache; 1-4 ws; 1 2 tk tiles, sprites; 1 2 bo; 3-5 dd variant 11 (CPU, Z80 page, voice)
logic [GFX_CLIENTS:0]       rr_req, rr_gnt, rr_rdy;
logic [GFX_CLIENTS:0][28:0] rr_addr;
logic [24:0]                pc_rr_addr;
logic [63:0]                rr_q;
wire  [GFX_CLIENTS-1:0]     row_gnt = rr_gnt[GFX_CLIENTS:1];
wire  [GFX_CLIENTS-1:0]     row_rdy = rr_rdy[GFX_CLIENTS:1];
wire  [28:0]                IDX0    = tk_pkg::IDX0;
assign rr_addr[0] = IDX0 + {4'd0, pc_rr_addr};
always_comb begin
    rr_req[GFX_CLIENTS:1]  = '0;
    rr_addr[GFX_CLIENTS:1] = '0;
    if (is_ws) begin
        rr_req[4:1] = ws_row_req;
        rr_addr[1]  = IDX0 + {4'd0, ws_row_addr[0]};
        rr_addr[2]  = IDX0 + {4'd0, ws_row_addr[1]};
        rr_addr[3]  = IDX0 + {4'd0, ws_row_addr[2]};
        rr_addr[4]  = IDX0 + {4'd0, ws_row_addr[3]};
    end else if (is_tk) begin
        rr_req[2:1] = tk_rr_req;
        rr_addr[1]  = tk_rr_addr[0];
        rr_addr[2]  = tk_rr_addr[1];
        if (is_pl) begin
            rr_req[5:3] = dd_row_req;
            rr_addr[3]  = dd_row_addr[0];
            rr_addr[4]  = dd_row_addr[1];
            rr_addr[5]  = dd_row_addr[2];
        end
    end else if (is_bo) begin
        rr_req[2:1] = bo_row_req;
        rr_addr[1]  = IDX0 + {4'd0, bo_row_addr[0]};
        rr_addr[2]  = IDX0 + {4'd0, bo_row_addr[1]};
    end
end

rom_rows #(.N(GFX_CLIENTS + 1), .INFL(ROW_INFL), .AW(29)) rows
(
    .clk(clk), .reset(reset),
    .req(rr_req), .addr(rr_addr), .gnt(rr_gnt), .rdy(rr_rdy), .q(rr_q),
    .row_req(ddr_row_req), .row_addr(ddr_row_addr), .row_q(ddr_row_q), .row_rdy(ddr_row_rdy)
);

ram_pool_pkg::pram_i_t [1:0] pc_pr_i;
ram_pool_pkg::pram_o_t [1:0] pc_pr_o;

prg_cache #(.IW(CACHE_IW)) prg
(
    .clk(clk), .reset(reset | is_tc | is_pl),
    .rd(prg_rd), .a(prg_a), .q(prg_q), .ok(prg_ok),
    .rr_req(rr_req[0]), .rr_addr(pc_rr_addr), .rr_gnt(rr_gnt[0]), .rr_rdy(rr_rdy[0]), .rr_q(rr_q),
    .pr_i(pc_pr_i), .pr_o(pc_pr_o)
);

assign ddr_byte_en   = is_ws ? ws_byte_en : is_dd ? dd_byte_en : is_bo ? bo_byte_en : is_sf ? sf_byte_en : 1'b0;
assign ddr_byte_addr = is_dd ? dd_byte_addr : IDX0 + {4'd0, is_ws ? ws_byte_addr : is_bo ? bo_byte_addr : is_sf ? sf_byte_addr : 25'd0};
assign ddr_ram_we    = is_ws ? ws_vram_we : is_bo ? bo_vram_we : is_pl ? dd_vram_we : 1'b0;
assign ddr_ram_addr  = is_pl ? dd_vram_addr : IDX0 + {4'd0, is_ws ? ws_vram_addr : is_bo ? bo_vram_addr : 25'd0};
assign ddr_ram_din   = is_ws ? ws_vram_din : is_bo ? bo_vram_din : is_pl ? dd_vram_din : '0;
assign ddr_ram_be    = is_ws ? ws_vram_be : is_bo ? bo_vram_be : is_pl ? dd_vram_be : '0;

/////////////////////////////  Shared RAM pool  /////////////////////////////

//   block 0 1   (32K x2)  work RAM hi lo: ws 8K, dd 8K, sf 32K, bo work RAM part 1; port B = hiscore
//   block 2 3   (16K x2)  palette hi lo: ws, dd, sf; bo work RAM part 2
//   block 4 5   (8K x2)   tile map hi lo: ws bg, dd fg + bg, sf bg 0 + 1; bo front bitmap (4 = first 8K, 5 = second 8K)
//   block 6 7   (4K x2)   text map hi lo: ws fg, dd (wf) text, sf fg; bo palette
//   block 8 9   (4K x2)   sprite RAM hi lo: ws, dd, sf
//   block 10    (4K)      sprite buffer, low bytes: dd, sf
//   block 11    (8K)      Z80 RAM: ws, dd, bo 2K, sf 2K + 4K
//   block 12 13 (2K x2)   sprite line buffer hi lo: ws, dd, sf; bo scan line rows
//   block 14 15 (16K 2K)  68000 program cache data, tags (dispatcher)
//   block 16-18 (4K x3)   tile cache of tk_video: layer A, layer B, text; 19 (512) text tags
//   block 20    (4K)      dd variant 11: program cache tags (its data = block 14)
//   block 21 22 (64K x2)  dd variant 11: RAM 400000-40FFFF + 420000-42FFFF hi lo
//   block 23 24 (2K x2)   dd variant 11: text cell bank table hi lo
//   block 25-28 (512 x4)  dd variant 11: sprite bank table hi lo, its buffered copy hi lo
ram_pool_pkg::pram_i_t [0:0] tc_pr_i;
ram_pool_pkg::pram_i_t [BRD_BLOCKS-1:0] brd_i, tk_pr_i;
ram_pool_pkg::pram_i_t [3:0] tk_ca_i;
ram_pool_pkg::pram_i_t [PX_BLOCKS-1:0] px_i;
ram_pool_pkg::pram_i_t [1:0] pcm_i;
ram_pool_pkg::pram_i_t [RAM_BLOCKS-1:0] pool_i;
ram_pool_pkg::pram_o_t [RAM_BLOCKS-1:0] pool_o;

assign brd_i   = is_tc ? {{(BRD_BLOCKS-1)*$bits(ram_pool_pkg::pram_i_t){1'b0}}, tc_pr_i} : is_ws ? ws_pr_i : is_tk ? tk_pr_i : is_bo ? bo_pr_i : '0;
logic [10:0] tk_txe_a;
logic  [8:0] tk_spe_a;
always_comb begin
    px_i = is_pl ? dd_px_i : '0;
    px_i[3].b_addr = {5'd0, tk_txe_a};
    px_i[4].b_addr = {5'd0, tk_txe_a};
    px_i[7].b_addr = {7'd0, tk_spe_a};
    px_i[8].b_addr = {7'd0, tk_spe_a};
    pcm_i = pc_pr_i;
    if (is_pl) pcm_i[0] = dd_pc_i;
end
assign pool_i  = {px_i, tk_ca_i, pcm_i, brd_i};
assign pc_pr_o = pool_o[BRD_BLOCKS+1:BRD_BLOCKS];

function automatic int ram_aw(input int n);
    case (n)
        0, 1:         ram_aw = 15;
        2, 3:         ram_aw = 14;
        4, 5, 11:     ram_aw = 13;
        6, 7:         ram_aw = 12;
        8, 9, 10:     ram_aw = 12;
        14:           ram_aw = CACHE_IW + 3;
        15:           ram_aw = CACHE_IW;
        16, 17, 18:   ram_aw = 12;
        19:           ram_aw = 9;
        20:           ram_aw = 12;
        21, 22:       ram_aw = 16;
        25, 26, 27, 28: ram_aw = 9;
        default:      ram_aw = 11;
    endcase
endfunction

genvar pn;
generate
    for (pn = 0; pn < RAM_BLOCKS; pn = pn + 1) begin : rpool
        localparam int AW = ram_aw(pn);
        dpram_dc #(.widthad_a(AW)) ram
        (
            .clock_a(clk), .address_a(pool_i[pn].a_addr[AW-1:0]), .data_a(pool_i[pn].a_d), .wren_a(pool_i[pn].a_we),
            .q_a(pool_o[pn].a_q),
            .clock_b(clk), .address_b(pool_i[pn].b_addr[AW-1:0]), .data_b(pool_i[pn].b_d), .wren_b(pool_i[pn].b_we),
            .q_b(pool_o[pn].b_q)
        );
    end
endgenerate

/////////////////////////////  Shared picture: dd, sf  /////////////////////////////

logic [12:0] tk_map_a;
logic [11:0] tk_txt_a, tk_src_a, tk_buf_wa, tk_buf_ra;
logic  [7:0] tk_buf_d, tk_ca_d;
logic        tk_buf_we, tk_ca_we, tk_lw_we, tk_lr_we;
logic [13:0] tk_ca_a, tk_cb_a, tk_pal_a;
logic [10:0] tk_lw_a, tk_lr_a;
logic [15:0] tk_lw_d;
logic  [1:0] tk_ca_s, tk_cb_s, tk_late;
always_ff @(posedge clk) begin
    tk_ca_s <= tk_ca_a[13:12];
    tk_cb_s <= tk_cb_a[13:12];
end
wire [7:0] tk_ca_q = tk_ca_s == 2'd0 ? pool_o[16].a_q : tk_ca_s == 2'd1 ? pool_o[17].a_q : tk_ca_s == 2'd2 ? pool_o[18].a_q : pool_o[19].a_q;
wire [7:0] tk_cb_q = tk_cb_s == 2'd0 ? pool_o[16].b_q : tk_cb_s == 2'd1 ? pool_o[17].b_q : pool_o[18].b_q;
always_comb begin
    tk_pr_i = is_sf ? sf_pr_i : dd_pr_i;
    tk_pr_i[2].b_addr  = {2'd0, tk_pal_a};
    tk_pr_i[3].b_addr  = {2'd0, tk_pal_a};
    tk_pr_i[4].b_addr  = {3'd0, tk_map_a};
    tk_pr_i[5].b_addr  = {3'd0, tk_map_a};
    tk_pr_i[7].b_addr  = {4'd0, tk_txt_a};
    tk_pr_i[9].b_addr  = {4'd0, tk_src_a};
    tk_pr_i[10].a_addr = {4'd0, tk_buf_wa};
    tk_pr_i[10].a_d    = tk_buf_d;
    tk_pr_i[10].a_we   = tk_buf_we;
    tk_pr_i[10].b_addr = {4'd0, tk_buf_ra};
    tk_pr_i[12].a_addr = {5'd0, tk_lw_a};
    tk_pr_i[12].a_d    = tk_lw_d[15:8];
    tk_pr_i[12].a_we   = tk_lw_we;
    tk_pr_i[12].b_addr = {5'd0, tk_lr_a};
    tk_pr_i[12].b_we   = tk_lr_we;
    tk_pr_i[13].a_addr = {5'd0, tk_lw_a};
    tk_pr_i[13].a_d    = tk_lw_d[7:0];
    tk_pr_i[13].a_we   = tk_lw_we;
    tk_pr_i[13].b_addr = {5'd0, tk_lr_a};
    tk_pr_i[13].b_we   = tk_lr_we;
    tk_ca_i = '0;
    tk_ca_i[0].a_addr = {4'd0, tk_ca_a[11:0]};
    tk_ca_i[0].a_d    = tk_ca_d;
    tk_ca_i[0].a_we   = tk_ca_we && tk_ca_a[13:12] == 2'd0;
    tk_ca_i[0].b_addr = {4'd0, tk_cb_a[11:0]};
    tk_ca_i[1].a_addr = {4'd0, tk_ca_a[11:0]};
    tk_ca_i[1].a_d    = tk_ca_d;
    tk_ca_i[1].a_we   = tk_ca_we && tk_ca_a[13:12] == 2'd1;
    tk_ca_i[1].b_addr = {4'd0, tk_cb_a[11:0]};
    tk_ca_i[2].a_addr = {4'd0, tk_ca_a[11:0]};
    tk_ca_i[2].a_d    = tk_ca_d;
    tk_ca_i[2].a_we   = tk_ca_we && tk_ca_a[13:12] == 2'd2;
    tk_ca_i[2].b_addr = {4'd0, tk_cb_a[11:0]};
    tk_ca_i[3].a_addr = {4'd0, tk_ca_a[11:0]};
    tk_ca_i[3].a_d    = tk_ca_d;
    tk_ca_i[3].a_we   = tk_ca_we && tk_ca_a[13:12] == 2'd3;
end

tk_video picture
(
    .clk(clk), .reset(reset | ~is_tk), .v(is_sf ? sf_vid_i : dd_vid_i), .o(tk_vid_o), .h_adj(h_adj), .v_adj(v_adj), .ce_pix(tk_ce),
    .rr_req(tk_rr_req), .rr_addr(tk_rr_addr), .rr_gnt(row_gnt[1:0]), .rr_rdy(row_rdy[1:0]), .rr_q(rr_q),
    .map_a(tk_map_a), .map_q({pool_o[4].b_q, pool_o[5].b_q}), .txt_a(tk_txt_a), .txt_q(pool_o[7].b_q),
    .src_a(tk_src_a), .src_q(pool_o[9].b_q),
    .buf_wa(tk_buf_wa), .buf_ra(tk_buf_ra), .buf_d(tk_buf_d), .buf_we(tk_buf_we), .buf_q(pool_o[10].b_q),
    .ca_a(tk_ca_a), .cb_a(tk_cb_a), .ca_d(tk_ca_d), .ca_we(tk_ca_we), .ca_q(tk_ca_q), .cb_q(tk_cb_q),
    .lw_a(tk_lw_a), .lr_a(tk_lr_a), .lw_d(tk_lw_d), .lw_we(tk_lw_we), .lr_we(tk_lr_we), .lr_q({pool_o[12].b_q, pool_o[13].b_q}),
    .txe_a(tk_txe_a), .txe_q({pool_o[23].b_q, pool_o[24].b_q}), .spe_a(tk_spe_a), .spe_q({pool_o[27].b_q, pool_o[28].b_q}),
    .pal_a(tk_pal_a), .pal_q({pool_o[2].b_q, pool_o[3].b_q}),
    .r(tk_r), .g(tk_g), .b(tk_b), .hs(tk_hs), .vs(tk_vs), .hblank(tk_hb), .vblank(tk_vb), .late(tk_late)
);

/////////////////////////////  Boards  /////////////////////////////

logic        tc_ce, tc_hs, tc_vs, tc_hb, tc_vb;
logic  [7:0] tc_r, tc_g, tc_b, tc_hs_d;
logic signed [15:0] tc_audio;

testcard_board testcard
(
    .clk(clk),
    .reset(reset | ~is_tc),
    .pause(pause),
    .ce_pix(tc_ce),
    .in_ports(in_ports[47:0]),
    .crt_flip(crt_flip),
    .h_adj(h_adj),
    .v_adj(v_adj),
    .video_r(tc_r),
    .video_g(tc_g),
    .video_b(tc_b),
    .video_hs(tc_hs),
    .video_vs(tc_vs),
    .video_hblank(tc_hb),
    .video_vblank(tc_vb),
    .audio(tc_audio),
    .hs_address(hs_address),
    .hs_data_in(hs_data_in),
    .hs_data_out(tc_hs_d),
    .hs_write(hs_write),
    .pr_i(tc_pr_i),
    .pr_o(pool_o[0:0])
);

ws_board ws
(
    .clk(clk), .reset(reset | ~is_ws), .pause(pause), .variant(variant), .ce_pix(ws_ce),
    .ce_p(ce_p), .ce_n(ce_n), .ce_fm(ce_fm), .ce_oki(ce_oki),
    .in_ports(in_ports),
    .m68k_0_i(ws_m68k_0_i), .m68k_0_o(m68k_0_o), .z80_0_i(ws_z80_0_i), .z80_0_o(z80_0_o),
    .ym2151_0_i(ws_ym2151_0_i), .ym2151_0_o(ym2151_0_o),
    .ym2203_0_i(ws_ym2203_0_i), .ym2203_0_o(ym2203_0_o), .ym2203_1_i(ws_ym2203_1_i), .ym2203_1_o(ym2203_1_o),
    .okim6295_0_i(ws_okim6295_0_i), .okim6295_0_o(okim6295_0_o),
    .rom0_a(ws_rom0_a), .rom0_d(rom0_d), .prg_rd(ws_prg_rd), .prg_a(ws_prg_a), .prg_q(prg_q), .prg_ok(prg_ok),
    .row_req(ws_row_req), .row_addr(ws_row_addr), .row_gnt(row_gnt[3:0]), .row_rdy(row_rdy[3:0]), .row_q(rr_q),
    .byte_en(ws_byte_en), .byte_addr(ws_byte_addr), .byte_q(ddr_byte_q), .byte_rdy(ddr_byte_rdy),
    .vram_we(ws_vram_we), .vram_addr(ws_vram_addr), .vram_din(ws_vram_din), .vram_be(ws_vram_be), .vram_wbusy(ddr_ram_wbusy),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .video_r(ws_r), .video_g(ws_g), .video_b(ws_b), .video_hs(ws_hs), .video_vs(ws_vs), .video_hblank(ws_hb), .video_vblank(ws_vb),
    .audio_l(ws_al), .audio_r(ws_ar),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(ws_hs_d), .hs_write(hs_write),
    .pr_i(ws_pr_i), .pr_o(pool_o[BRD_BLOCKS-1:0])
);

dd_board dd
(
    .clk(clk), .reset(reset | ~is_dd), .pause(pause), .variant(variant), .wide_en(wide_en), .a17_inv(game_flags2[0]), .ce_fm(ce_fm), .ce_oki(ce_oki), .in_ports(in_ports),
    .m68k_0_i(dd_m68k_0_i), .m68k_0_o(m68k_0_o), .z80_0_i(dd_z80_0_i), .z80_0_o(z80_0_o),
    .ym2151_0_i(dd_ym2151_0_i), .ym2151_0_o(ym2151_0_o), .okim6295_0_i(dd_okim6295_0_i), .okim6295_0_o(okim6295_0_o),
    .okim6295_1_i(dd_okim6295_1_i), .okim6295_1_o(okim6295_1_o),
    .rom0_a(dd_rom0_a), .rom0_d(rom0_d), .prg_rd(dd_prg_rd), .prg_a(dd_prg_a), .prg_q(prg_q), .prg_ok(prg_ok),
    .rom0_we(dd_rom0_we), .rom0_wa(dd_rom0_wa), .rom0_wd(dd_rom0_wd),
    .byte_en(dd_byte_en), .byte_addr(dd_byte_addr), .byte_q(ddr_byte_q), .byte_rdy(ddr_byte_rdy),
    .row_req(dd_row_req), .row_addr(dd_row_addr), .row_rdy(row_rdy[4:2]), .row_q(rr_q),
    .vram_we(dd_vram_we), .vram_addr(dd_vram_addr), .vram_din(dd_vram_din), .vram_be(dd_vram_be), .vram_wbusy(ddr_ram_wbusy),
    .crt_flip(crt_flip), .vid_i(dd_vid_i), .vid_o(tk_vid_o),
    .audio_l(dd_al), .audio_r(dd_ar),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(dd_hs_d), .hs_write(hs_write),
    .pr_i(dd_pr_i), .pr_o(pool_o[BRD_BLOCKS-1:0]),
    .px_i(dd_px_i), .px_o(pool_o[RAM_BLOCKS-1:20]), .pc_i(dd_pc_i), .pc_o(pool_o[14])
);

bo_board bo
(
    .clk(clk), .reset(reset | ~is_bo), .pause(pause), .ce_pix(bo_ce), .ce_fm(ce_fm), .ce_oki(ce_oki), .in_ports(in_ports),
    .m68k_0_i(bo_m68k_0_i), .m68k_0_o(m68k_0_o), .z80_0_i(bo_z80_0_i), .z80_0_o(z80_0_o),
    .ym2151_0_i(bo_ym2151_0_i), .ym2151_0_o(ym2151_0_o), .okim6295_0_i(bo_okim6295_0_i), .okim6295_0_o(okim6295_0_o),
    .rom0_a(bo_rom0_a), .rom0_d(rom0_d), .prg_rd(bo_prg_rd), .prg_a(bo_prg_a), .prg_q(prg_q), .prg_ok(prg_ok),
    .byte_en(bo_byte_en), .byte_addr(bo_byte_addr), .byte_q(ddr_byte_q), .byte_rdy(ddr_byte_rdy),
    .row_req(bo_row_req), .row_addr(bo_row_addr), .row_gnt(row_gnt[1:0]), .row_rdy(row_rdy[1:0]), .row_q(rr_q),
    .vram_we(bo_vram_we), .vram_addr(bo_vram_addr), .vram_din(bo_vram_din), .vram_be(bo_vram_be), .vram_wbusy(ddr_ram_wbusy),
    .crt_flip(crt_flip), .h_adj(h_adj), .v_adj(v_adj),
    .video_r(bo_r), .video_g(bo_g), .video_b(bo_b), .video_hs(bo_hs), .video_vs(bo_vs), .video_hblank(bo_hb), .video_vblank(bo_vb),
    .audio_l(bo_al), .audio_r(bo_ar),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(bo_hs_d), .hs_write(hs_write),
    .pr_i(bo_pr_i), .pr_o(pool_o[BRD_BLOCKS-1:0])
);

sf_board sf
(
    .clk(clk), .reset(reset | ~is_sf), .pause(pause), .ce_fm(ce_fm), .ce_oki(ce_oki), .in_ports(in_ports),
    .m68k_0_i(sf_m68k_0_i), .m68k_0_o(m68k_0_o), .z80_0_i(sf_z80_0_i), .z80_0_o(z80_0_o),
    .ym2151_0_i(sf_ym2151_0_i), .ym2151_0_o(ym2151_0_o), .okim6295_0_i(sf_okim6295_0_i), .okim6295_0_o(okim6295_0_o),
    .rom0_a(sf_rom0_a), .rom0_d(rom0_d), .prg_rd(sf_prg_rd), .prg_a(sf_prg_a), .prg_q(prg_q), .prg_ok(prg_ok),
    .byte_en(sf_byte_en), .byte_addr(sf_byte_addr), .byte_q(ddr_byte_q), .byte_rdy(ddr_byte_rdy),
    .crt_flip(crt_flip), .vid_i(sf_vid_i), .vid_o(tk_vid_o),
    .audio_l(sf_al), .audio_r(sf_ar),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(sf_hs_d), .hs_write(hs_write),
    .pr_i(sf_pr_i), .pr_o(pool_o[BRD_BLOCKS-1:0])
);

assign ce_pix = is_tc ? tc_ce : is_ws ? ws_ce : is_tk ? tk_ce : is_bo ? bo_ce : 1'b0;
assign video_r = is_tc ? tc_r : is_ws ? ws_r : is_tk ? tk_r : is_bo ? bo_r : 8'd0;
assign video_g = is_tc ? tc_g : is_ws ? ws_g : is_tk ? tk_g : is_bo ? bo_g : 8'd0;
assign video_b = is_tc ? tc_b : is_ws ? ws_b : is_tk ? tk_b : is_bo ? bo_b : 8'd0;
assign video_hs = is_tc ? tc_hs : is_ws ? ws_hs : is_tk ? tk_hs : is_bo ? bo_hs : 1'b0;
assign video_vs = is_tc ? tc_vs : is_ws ? ws_vs : is_tk ? tk_vs : is_bo ? bo_vs : 1'b0;
assign video_hblank = is_tc ? tc_hb : is_ws ? ws_hb : is_tk ? tk_hb : is_bo ? bo_hb : 1'b1;
assign video_vblank = is_tc ? tc_vb : is_ws ? ws_vb : is_tk ? tk_vb : is_bo ? bo_vb : 1'b1;
assign audio_l = is_tc ? tc_audio : is_ws ? ws_al : is_dd ? dd_al : is_bo ? bo_al : is_sf ? sf_al : 16'sd0;
assign audio_r = is_tc ? tc_audio : is_ws ? ws_ar : is_dd ? dd_ar : is_bo ? bo_ar : is_sf ? sf_ar : 16'sd0;
assign hs_data_out = is_tc ? tc_hs_d : is_ws ? ws_hs_d : is_dd ? dd_hs_d : is_bo ? bo_hs_d : is_sf ? sf_hs_d : 8'd0;

endmodule
