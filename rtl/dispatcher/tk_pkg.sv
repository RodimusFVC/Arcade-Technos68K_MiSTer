//============================================================================
//  tk_pkg - bus between the dd / sf boards and the shared picture (tk_video)
//  Copyright (C) 2026 Rodimus
//============================================================================
package tk_pkg;

typedef struct packed {
    logic        sf;                    // Shadow Force: 6-bit tiles, 5-bit sprites, its sprite list and palette layout
    logic        wf;                    // WrestleFest palette layout, 4096 tiles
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
