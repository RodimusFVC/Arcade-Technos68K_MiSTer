//============================================================================
//  board_template.sv - Technos68K board template (NOT in files.qip, never compiled).
//  Copyright (C) 2026 Rodimus
//
//  Boards never instantiate a CPU, sound chip, ROM store or board RAM. Drive the pool ports. Copy this file to start a board.
//  Pools: rtl/technos68k_dispatcher.sv (chip_pool_pkg slots, Shared ROM blocks, Shared RAM pool rpool + block map).
//  Boards go in rtl/boards/<board>/; replace the board's tie-off in the dispatcher.
//  Unused pool outputs: drive the dispatcher's idle value (m68k: reset_n and halt_n low together).
//  CRT Flip is mandatory: crt_flip mirrors the picture 180 degrees inside the board (HDMI follows).
//  Slots of in_ports, 8 bits each: P1, P2, P3, P4 / extra buttons, SYSTEM, SW1, SW2, spare.
//============================================================================

module board_template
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

endmodule
