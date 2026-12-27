//============================================================================
//  tk_pkg - bus between the dd / sf boards and tk_video
//  Copyright (C) 2026 Rodimus
//============================================================================
package tk_pkg;

// DDR3 image offsets (bytes above 0x28000000): the index-0 image, then the WrestleFest Plus files as dumped
localparam logic [28:0] IDX0 = 29'h14000000;
localparam logic [28:0] PSPR = 29'h00000000;
localparam logic [28:0] PBG  = 29'h10000000;
localparam logic [28:0] PDAT = 29'h11000000;
localparam logic [28:0] PPRG = 29'h11800000;
localparam logic [28:0] PFG  = 29'h11A00000;
localparam logic [28:0] PVOX = 29'h11C00000;
localparam logic [28:0] POKI = 29'h11E00000;
localparam logic [28:0] PSND = 29'h12200000;
localparam logic [28:0] PCPA = 29'h12300000;
localparam logic [28:0] PRAM = 29'h12400000;

typedef struct packed {
    logic        sf;                    // Shadow Force: 6-bit tiles, 5-bit sprites, its sprite list and palette layout
    logic        wf;                    // WrestleFest palette layout, 4096 tiles
    logic        plus;                  // WrestleFest Plus: bank / palette tables for sprites and text cells
    logic        pbg;                   // WrestleFest Plus: layer A shows the street tiles (packed, 256 palettes)
    logic [15:0] front;                 // WrestleFest Plus: first, last Plus palette whose sprites go in front of everything (0 = none)
    logic        wide;                  // WrestleFest Plus wide camera: 384 x 288 in 456 x 312, dot = clk / 6
    logic        crop;                  // the wide camera's picture, its middle 320 x 240 at the board's own timing
    logic        text;                  // 64 x 32 text layer present
    logic        bot_a;                 // layer A (2 words per tile) at the bottom, else layer B (1 word)
    logic        top_f;                 // the upper layer hides sprites
    logic        big;                   // 512 sprites, else 256
    logic        rgb555;
    logic        flip;
    logic        tileb;                 // layer B code bit 12
    logic        spr_x2;                // sprites 2 dots to the right (WrestleFest bootleg)
    logic        spr_copy;              // pulse: copy the sprite list to its buffer
    logic  [8:0] sxa, sya, sxb, syb;
    logic  [7:0] brt;
} vid_i_t;

typedef struct packed {
    logic  [8:0] scan;                  // line being drawn, 0-271; it is shown one line later
    logic        line_start;            // first clock of a line
} vid_o_t;

endpackage
