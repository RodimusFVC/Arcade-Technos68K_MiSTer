//============================================================================
//  dd_plus - WWF WrestleFest Plus: the extra hardware of HeyBotcha's expansion (variant 11 of dd_board)
//  Copyright (C) 2026 Rodimus
//
//  Based on MAME technos/ddragon3.cpp, ddragon3_v.cpp (copyright-holders: Bryan McPhail, David Haywood)
//  The Plus hardware is the one HeyBotcha's WrestleFest Plus driver patch defines (wrestlefest_plus_driver.patch)
//
//  68000:  000000-07FFFF  program, copy A (4C0000 = 0) or copy B (the switched patch words in)
//          200000-3FFFFF  Plus program          800000-FFFFFF  Plus data
//          400000-43FFFF  RAM: x0xxxx block RAM, x1xxxx DDR3
//          480000-4803FF  sprite bank / palette table (buffered with the sprite list)
//          484000-484FFF  text cell bank / palette table (a text RAM write clears its cell)
//          4C0000 patches on, 4C0010 voice ADPCM, 4C0012 its bank, 4C0020 street tiles, 4C0022 wide, 4C0024 front palettes
//  After reset: RAM cleared, the program copied word-wise into copy A and copy B, the patch list of the Plus program
//  written into them, the Z80 program given its music page stub. busy is high meanwhile.
//============================================================================

module dd_plus
(
    input  logic        clk,
    input  logic        reset,
    input  logic        ce_oki,
    output logic        busy,

    input  logic [23:0] a,
    input  logic [15:0] dout,
    input  logic        mem,
    input  logic        rw,
    input  logic        wr_h,
    input  logic        wr_l,
    output logic        cs,
    output logic [15:0] din,
    output logic        ok,
    input  logic        txt_wr,
    input  logic        copy,
    output logic        bg_on,
    output logic        wide_on,
    output logic [15:0] front,

    input  logic        zpg_en,
    input  logic [16:0] zpg_a,
    output logic  [7:0] zpg_q,
    output logic        zpg_ok,

    output chip_pool_pkg::okim6295_i_t okim6295_1_i,
    input  chip_pool_pkg::okim6295_o_t okim6295_1_o,

    output logic  [2:0]       row_req,
    output logic  [2:0][28:0] row_addr,
    input  logic  [2:0]       row_rdy,
    input  logic [63:0]       row_q,
    output logic        vram_we,
    output logic [28:0] vram_addr,
    output logic [63:0] vram_din,
    output logic  [7:0] vram_be,
    input  logic        vram_wbusy,

    output logic        rom0_we,
    output logic [15:0] rom0_wa,
    output logic  [7:0] rom0_wd,

    output ram_pool_pkg::pram_i_t [8:0] px_i,
    input  ram_pool_pkg::pram_o_t [8:0] px_o,
    output ram_pool_pkg::pram_i_t pc_i,
    input  ram_pool_pkg::pram_o_t pc_o
);

localparam int IW = 11;

/////////////////////////////  68000 decode  /////////////////////////////

wire c_rom0 = a[23:19] == 5'd0;
wire c_prg  = a[23:21] == 3'b001;
wire c_dat  = a[23];
wire c_ram  = a[23:18] == 6'b010000;
wire c_ext  = a[23:10] == 14'h1200;
wire c_fgx  = a[23:12] == 12'h484;
wire c_reg  = a[23:8] == 16'h4C00;
wire c_romx = c_rom0 || c_prg || c_dat;
wire c_blk  = c_ram && !a[16];
wire c_ddr  = c_ram && a[16];
assign cs = c_romx || c_ram || c_ext || c_fgx || c_reg;

logic        plus_on;
logic [15:0] bg_r, wide_r;
logic  [2:0] vbank;
logic        vwr, vwr_q;
wire  [6:0]  rsel = a[7:1];
wire  [15:0] wdat = {wr_h ? dout[15:8] : 8'd0, wr_l ? dout[7:0] : 8'd0};
assign bg_on   = bg_r != 16'd0;
assign wide_on = wide_r != 16'd0;
always_ff @(posedge clk) begin
    vwr   <= c_reg && wr_l && rsel == 7'h08;
    vwr_q <= vwr;
    if (c_reg && (wr_h || wr_l)) case (rsel)
        7'h00:   plus_on <= wdat != 16'd0;
        7'h09:   if (wr_l) vbank <= dout[2:0];
        7'h10:   begin if (wr_h) bg_r[15:8] <= dout[15:8]; if (wr_l) bg_r[7:0] <= dout[7:0]; end
        7'h11:   begin if (wr_h) wide_r[15:8] <= dout[15:8]; if (wr_l) wide_r[7:0] <= dout[7:0]; end
        7'h12:   begin if (wr_h) front[15:8] <= dout[15:8]; if (wr_l) front[7:0] <= dout[7:0]; end
        default: ;
    endcase
    if (reset) begin
        plus_on <= 1'b0;
        bg_r    <= '0;
        wide_r  <= '0;
        front   <= '0;
        vbank   <= '0;
        vwr     <= 1'b0;
        vwr_q   <= 1'b0;
    end
end

/////////////////////////////  ROM cache, DDR3 RAM, reset-time work  /////////////////////////////

wire [28:0] ix   = c_rom0 ? tk_pkg::PCPA + {9'd0, plus_on, a[18:1], 1'b0} :
                   c_prg  ? tk_pkg::PPRG + {8'd0, a[20:1], 1'b0} : tk_pkg::PDAT + {6'd0, a[22:1], 1'b0};
wire        swap = !c_rom0;
wire [25:0] row  = ix[28:3];
wire [IW-1:0] idx = row[IW-1:0];
wire [15:0] want = {1'b1, row[IW+14:IW]};

typedef enum logic [5:0] {
    I_DLY, I_CLR, I_ZR, I_CPE, I_CPEW, I_CPOW, I_CPW,
    I_GW, I_GWW, I_P0, I_P1, I_P2, I_H0, I_H1, I_H2, I_J1, I_J2, I_N, I_D0, I_D1, I_DW,
    I_GB, I_GBW, I_Z0, I_ZH, I_ZH1, I_ZS, I_ZC, I_ZT, I_ZT1,
    R_RUN, R_FWAIT, R_FWR, R_FTAG, R_RWAIT
} st_t;
st_t st, ret;
wire ini = st != R_RUN && st != R_FWAIT && st != R_FWR && st != R_FTAG && st != R_RWAIT;
assign busy = ini;

wire rd_rom  = mem && rw && c_romx && !ini;
wire rd_dram = mem && rw && c_ddr && !ini;
wire wr_dram = mem && !rw && c_ddr && !ini;

logic [27:0] lk_ix;
logic        lk_v;
wire         lk_same = lk_v && rd_rom && lk_ix == ix[28:1];
wire         hit     = lk_same && {px_o[0].a_q, px_o[0].b_q} == want;
wire         miss    = lk_same && {px_o[0].a_q, px_o[0].b_q} != want;
wire  [15:0] rom_q   = swap ? {pc_o.b_q, pc_o.a_q} : {pc_o.a_q, pc_o.b_q};

logic [63:0] fd;
logic [25:0] frow;
logic  [1:0] fk;

logic [63:0] hr_d;
logic [14:0] hr_row;
logic        hr_v, wdone, wcool;
wire         dr_hit = hr_v && hr_row == a[17:3];
wire   [3:0] hsh    = {a[2:1], 2'b00};
wire  [15:0] hr_w   = {hr_d[{a[2:1], 4'b0000} +: 8], hr_d[{a[2:1], 4'b1000} +: 8]};
wire         can_wr = !vram_wbusy && !wcool && !vram_we;

logic [16:0] ic;
logic [63:0] ev, od;
logic  [1:0] wk;
logic [63:0] sr_d, zr_d;
logic [17:0] sr_row;
logic  [6:0] zr_row;
logic        sr_v, zr_v;
logic [19:0] gp;
logic [15:0] gw, ahi;
logic [20:0] p, lim, pe;
logic  [4:0] jumps;
logic        alw, second;
logic [18:0] pa;
logic [14:0] nw;
logic  [9:0] gb;
logic  [7:0] gbv, zi, zn;

wire  [31:0] off32 = {ahi, gw};
wire  [20:0] p3    = p + 21'd3;
wire  [20:0] nhalf = {5'd0, gw[15:1]} + {20'd0, gw[0]};
wire  [63:0] cp_lo = {od[31:24], ev[31:24], od[23:16], ev[23:16], od[15:8], ev[15:8], od[7:0], ev[7:0]};
wire  [63:0] cp_hi = {od[63:56], ev[63:56], od[55:48], ev[55:48], od[47:40], ev[47:40], od[39:32], ev[39:32]};

function automatic logic [7:0] stub(input logic [3:0] n);
    case (n)
        4'd0:    stub = 8'h32;
        4'd1:    stub = 8'h07;
        4'd2:    stub = 8'hC0;
        4'd3:    stub = 8'hF5;
        4'd4:    stub = 8'hD6;
        4'd5:    stub = 8'h13;
        4'd6:    stub = 8'h30;
        4'd7:    stub = 8'h02;
        4'd8:    stub = 8'h3E;
        4'd9:    stub = 8'hFF;
        4'd10:   stub = 8'h3C;
        4'd11:   stub = 8'h32;
        4'd12:   stub = 8'h00;
        4'd13:   stub = 8'hF8;
        4'd14:   stub = 8'hF1;
        default: stub = 8'hC9;
    endcase
endfunction

logic        f_req;
logic [28:0] f_addr;
assign row_req[0]  = f_req;
assign row_addr[0] = f_addr;
wire         f_rdy = row_rdy[0];

always_ff @(posedge clk) begin
    f_req   <= 1'b0;
    vram_we <= 1'b0;
    rom0_we <= 1'b0;
    wcool   <= vram_we;
    lk_ix   <= ix[28:1];
    lk_v    <= st == R_RUN && rd_rom;
    if (!mem) wdone <= 1'b0;

    case (st)
        I_DLY: begin
            ic <= ic + 17'd1;
            if (ic[8]) begin ic <= '0; st <= I_CLR; end
        end
        I_CLR: begin
            ic <= ic + 17'd1;
            if (ic[15:0] == 16'hFFFF) begin ic <= '0; st <= I_ZR; end
        end
        I_ZR: if (can_wr) begin
            vram_we   <= 1'b1;
            vram_addr <= tk_pkg::PRAM + {11'd0, ic[14:0], 3'b000};
            vram_din  <= '0;
            vram_be   <= 8'hFF;
            ic        <= ic + 17'd1;
            if (ic[14:0] == 15'h7FFF) begin ic <= '0; st <= I_CPE; end
        end
        I_CPE: begin
            f_req  <= 1'b1;
            f_addr <= tk_pkg::IDX0 + {11'd0, ic[14:0], 3'b000};
            st     <= I_CPEW;
        end
        I_CPEW: if (f_rdy) begin
            ev     <= row_q;
            f_req  <= 1'b1;
            f_addr <= tk_pkg::IDX0 + 29'h0080000 + {11'd0, ic[14:0], 3'b000};
            st     <= I_CPOW;
        end
        I_CPOW: if (f_rdy) begin
            od <= row_q;
            wk <= '0;
            st <= I_CPW;
        end
        I_CPW: if (can_wr) begin
            vram_we   <= 1'b1;
            vram_addr <= tk_pkg::PCPA + {9'd0, wk[1], ic[14:0], wk[0], 3'b000};
            vram_din  <= wk[0] ? cp_hi : cp_lo;
            vram_be   <= 8'hFF;
            wk        <= wk + 2'd1;
            if (wk == 2'd3) begin
                ic <= ic + 17'd1;
                st <= ic[14:0] == 15'h7FFF ? I_P0 : I_CPE;
            end
        end

        // word gp of the Plus program -> gw, then state ret
        I_GW: if (sr_v && sr_row == gp[19:2]) begin
            gw <= sr_d[{gp[1:0], 4'b0000} +: 16];
            st <= ret;
        end else begin
            f_req  <= 1'b1;
            f_addr <= tk_pkg::PPRG + {8'd0, gp[19:2], 3'b000};
            st     <= I_GWW;
        end
        I_GWW: if (f_rdy) begin
            sr_d   <= row_q;
            sr_row <= gp[19:2];
            sr_v   <= 1'b1;
            st     <= I_GW;
        end
        I_P0: begin gp <= 20'd0; ret <= I_P1; st <= I_GW; end
        I_P1: if (gw != 16'h5746) st <= I_Z0; else begin gp <= 20'd1; ret <= I_P2; st <= I_GW; end
        I_P2: if (gw != 16'h5031) st <= I_Z0; else begin
            p     <= 21'd2;
            lim   <= 21'h001000;
            jumps <= '0;
            st    <= I_H0;
        end
        I_H0: if (p + 21'd2 > lim) st <= I_Z0; else begin gp <= p[19:0]; ret <= I_H1; st <= I_GW; end
        I_H1: begin ahi <= gw; gp <= p[19:0] + 20'd1; ret <= I_H2; st <= I_GW; end
        I_H2: begin
            if (off32 == 32'hFFFFFFFF) st <= I_Z0;
            else if (off32 == 32'hFFFFFFFE) begin
                if (p + 21'd4 > lim || jumps == 5'd16) st <= I_Z0;
                else begin jumps <= jumps + 5'd1; gp <= p[19:0] + 20'd2; ret <= I_J1; st <= I_GW; end
            end else begin
                alw <= ahi[15];
                pa  <= {ahi[2:0], gw};
                if ({ahi[7:0], gw} >= 24'h080000) st <= I_Z0;
                else begin gp <= p[19:0] + 20'd2; ret <= I_N; st <= I_GW; end
            end
        end
        I_J1: begin ahi <= gw; gp <= p[19:0] + 20'd3; ret <= I_J2; st <= I_GW; end
        I_J2: begin
            if (off32[0] || off32[31:1] < 31'd2 || off32[31:1] >= 31'h00100000) st <= I_Z0;
            else begin p <= off32[21:1]; lim <= 21'h100000; st <= I_H0; end
        end
        I_N: begin
            if (lim > 21'h001000 && p3 + nhalf > lim) st <= I_Z0;
            else begin
                p  <= p3;
                pe <= p3 + nhalf;
                nw <= gw[15:1];
                st <= I_D0;
            end
        end
        I_D0: if (nw == 15'd0) begin p <= pe; st <= I_H0; end else begin gp <= p[19:0]; ret <= I_D1; second <= 1'b0; st <= I_GW; end
        I_D1: st <= I_DW;
        I_DW: if (can_wr) begin
            vram_we   <= 1'b1;
            vram_addr <= tk_pkg::PCPA + {9'd0, !second, pa[18:3], 3'b000};
            vram_din  <= {48'd0, gw[7:0], gw[15:8]} << {pa[2:1], 4'b0000};
            vram_be   <= 8'b00000011 << {pa[2:1], 1'b0};
            if (alw && !second) second <= 1'b1;
            else begin
                pa <= pa + 19'd2;
                p  <= p + 21'd1;
                nw <= nw - 15'd1;
                st <= I_D0;
            end
        end

        // byte gb of the music image -> gbv, then state ret
        I_GB: if (zr_v && zr_row == gb[9:3]) begin
            gbv <= zr_d[{gb[2:0], 3'b000} +: 8];
            st  <= ret;
        end else begin
            f_req  <= 1'b1;
            f_addr <= tk_pkg::PSND + {19'd0, gb[9:3], 3'b000};
            st     <= I_GBW;
        end
        I_GBW: if (f_rdy) begin
            zr_d   <= row_q;
            zr_row <= gb[9:3];
            zr_v   <= 1'b1;
            st     <= I_GB;
        end
        I_Z0: begin zi <= '0; st <= I_ZH; end
        I_ZH: begin gb <= {2'd0, zi}; ret <= I_ZH1; st <= I_GB; end
        I_ZH1: begin
            zi <= zi + 8'd1;
            st <= I_ZH;
            case (zi)
                8'd0:    if (gbv != 8'h57) st <= R_RUN;
                8'd1:    if (gbv != 8'h46) st <= R_RUN;
                8'd2:    if (gbv != 8'h53) st <= R_RUN;
                8'd3:    if (gbv != 8'h4E) st <= R_RUN;
                default: begin
                    zn <= {gbv[2:0], 4'b0000} + {3'd0, gbv[2:0], 2'b00};
                    zi <= '0;
                    st <= gbv == 8'd0 || gbv > 8'd7 ? R_RUN : I_ZS;
                end
            endcase
        end
        I_ZS: begin
            rom0_we <= 1'b1;
            rom0_wa <= 16'h0043 + {12'd0, zi[3:0]};
            rom0_wd <= stub(zi[3:0]);
            zi      <= zi + 8'd1;
            if (zi[3:0] == 4'd15) begin zi <= '0; st <= I_ZC; end
        end
        I_ZC: begin
            rom0_we <= 1'b1;
            rom0_wa <= 16'h0369 + {14'd0, zi[1:0]};
            rom0_wd <= zi[1:0] == 2'd0 ? 8'hCD : zi[1:0] == 2'd1 ? 8'h43 : 8'h00;
            zi      <= zi + 8'd1;
            if (zi[1:0] == 2'd2) begin zi <= '0; st <= I_ZT; end
        end
        I_ZT: if (zi == zn) st <= R_RUN; else begin gb <= 10'd8 + {2'd0, zi}; ret <= I_ZT1; st <= I_GB; end
        I_ZT1: begin
            rom0_we <= 1'b1;
            rom0_wa <= 16'h268C + {8'd0, zi};
            rom0_wd <= gbv;
            zi      <= zi + 8'd1;
            st      <= I_ZT;
        end

        R_RUN: begin
            if (miss) begin
                f_req  <= 1'b1;
                f_addr <= {row, 3'b000};
                frow   <= row;
                st     <= R_FWAIT;
            end else if (rd_dram && !dr_hit) begin
                f_req  <= 1'b1;
                f_addr <= tk_pkg::PRAM + {11'd0, a[17:3], 3'b000};
                st     <= R_RWAIT;
            end else if (wr_dram && !wdone && can_wr) begin
                vram_we   <= 1'b1;
                vram_addr <= tk_pkg::PRAM + {11'd0, a[17:3], 3'b000};
                vram_din  <= {48'd0, dout[7:0], dout[15:8]} << {a[2:1], 4'b0000};
                vram_be   <= {6'd0, wr_l, wr_h} << {a[2:1], 1'b0};
                wdone     <= 1'b1;
                if (dr_hit) begin
                    if (wr_h) hr_d[{a[2:1], 4'b0000} +: 8] <= dout[15:8];
                    if (wr_l) hr_d[{a[2:1], 4'b1000} +: 8] <= dout[7:0];
                end
            end
        end
        R_FWAIT: if (f_rdy) begin
            fd <= row_q;
            fk <= '0;
            st <= R_FWR;
        end
        R_FWR: begin
            fk <= fk + 2'd1;
            if (fk == 2'd3) st <= R_FTAG;
        end
        R_FTAG: st <= R_RUN;
        R_RWAIT: if (f_rdy) begin
            hr_d   <= row_q;
            hr_row <= a[17:3];
            hr_v   <= 1'b1;
            st     <= R_RUN;
        end
        default: st <= R_RUN;
    endcase

    if (reset) begin
        st      <= I_DLY;
        ic      <= '0;
        f_req   <= 1'b0;
        vram_we <= 1'b0;
        rom0_we <= 1'b0;
        lk_v    <= 1'b0;
        hr_v    <= 1'b0;
        sr_v    <= 1'b0;
        zr_v    <= 1'b0;
        wdone   <= 1'b0;
        wcool   <= 1'b0;
    end
end

/////////////////////////////  Sprite table copy  /////////////////////////////

logic  [9:0] ck;
logic  [8:0] ck1;
logic        cv1;
always_ff @(posedge clk) begin
    ck1 <= ck[8:0];
    cv1 <= !ck[9];
    if (!ck[9]) ck <= ck + 10'd1;
    if (copy) ck <= '0;
    if (reset) begin
        ck  <= 10'h200;
        cv1 <= 1'b0;
    end
end

/////////////////////////////  Pool RAM  /////////////////////////////

wire clr = st == I_CLR;
always_comb begin
    px_i = '0;
    pc_i = '0;

    // 0: cache tags, {row, byte}
    px_i[0].a_addr = {4'd0, idx, 1'b0};
    px_i[0].b_addr = {4'd0, idx, 1'b1};
    pc_i.a_addr    = {2'd0, idx, ix[2:1], 1'b0};
    pc_i.b_addr    = {2'd0, idx, ix[2:1], 1'b1};
    if (st == R_FWR) begin
        pc_i.a_addr = {2'd0, frow[IW-1:0], fk, 1'b0};
        pc_i.a_d    = fd[{fk, 4'b0000} +: 8];
        pc_i.a_we   = 1'b1;
        pc_i.b_addr = {2'd0, frow[IW-1:0], fk, 1'b1};
        pc_i.b_d    = fd[{fk, 4'b1000} +: 8];
        pc_i.b_we   = 1'b1;
    end
    if (st == R_FTAG) begin
        px_i[0].a_addr = {4'd0, frow[IW-1:0], 1'b0};
        px_i[0].a_d    = {1'b1, frow[IW+14:IW+8]};
        px_i[0].a_we   = 1'b1;
        px_i[0].b_addr = {4'd0, frow[IW-1:0], 1'b1};
        px_i[0].b_d    = frow[IW+7:IW];
        px_i[0].b_we   = 1'b1;
    end

    // 1 2: RAM 400000-40FFFF, 420000-42FFFF
    px_i[1].a_addr = {a[17], a[15:1]};
    px_i[1].a_d    = dout[15:8];
    px_i[1].a_we   = wr_h && c_blk;
    px_i[2].a_addr = {a[17], a[15:1]};
    px_i[2].a_d    = dout[7:0];
    px_i[2].a_we   = wr_l && c_blk;

    // 3 4: text cell table (port B: the picture)
    px_i[3].a_addr = c_fgx ? {5'd0, a[11:1]} : {5'd0, a[12:2]};
    px_i[3].a_d    = c_fgx ? dout[15:8] : 8'd0;
    px_i[3].a_we   = (wr_h && c_fgx) || txt_wr;
    px_i[4].a_addr = px_i[3].a_addr;
    px_i[4].a_d    = c_fgx ? dout[7:0] : 8'd0;
    px_i[4].a_we   = (wr_l && c_fgx) || txt_wr;

    // 5 6: sprite table, live; 7 8: its buffered copy (port B: the picture)
    px_i[5].a_addr = {7'd0, a[9:1]};
    px_i[5].a_d    = dout[15:8];
    px_i[5].a_we   = wr_h && c_ext;
    px_i[5].b_addr = {7'd0, ck[8:0]};
    px_i[6].a_addr = {7'd0, a[9:1]};
    px_i[6].a_d    = dout[7:0];
    px_i[6].a_we   = wr_l && c_ext;
    px_i[6].b_addr = {7'd0, ck[8:0]};
    px_i[7].a_addr = {7'd0, ck1};
    px_i[7].a_d    = px_o[5].b_q;
    px_i[7].a_we   = cv1;
    px_i[8].a_addr = {7'd0, ck1};
    px_i[8].a_d    = px_o[6].b_q;
    px_i[8].a_we   = cv1;

    if (clr) begin
        px_i[0].a_addr = {4'd0, ic[11:0]};
        px_i[0].a_d    = 8'd0;
        px_i[0].a_we   = 1'b1;
        px_i[1].a_addr = ic[15:0];
        px_i[1].a_d    = 8'd0;
        px_i[1].a_we   = 1'b1;
        px_i[2].a_addr = ic[15:0];
        px_i[2].a_d    = 8'd0;
        px_i[2].a_we   = 1'b1;
        px_i[3].a_addr = {5'd0, ic[10:0]};
        px_i[3].a_d    = 8'd0;
        px_i[3].a_we   = 1'b1;
        px_i[4].a_addr = {5'd0, ic[10:0]};
        px_i[4].a_d    = 8'd0;
        px_i[4].a_we   = 1'b1;
        px_i[5].a_addr = {7'd0, ic[8:0]};
        px_i[5].a_d    = 8'd0;
        px_i[5].a_we   = 1'b1;
        px_i[6].a_addr = {7'd0, ic[8:0]};
        px_i[6].a_d    = 8'd0;
        px_i[6].a_we   = 1'b1;
        px_i[7].a_addr = {7'd0, ic[8:0]};
        px_i[7].a_d    = 8'd0;
        px_i[7].a_we   = 1'b1;
        px_i[8].a_addr = {7'd0, ic[8:0]};
        px_i[8].a_d    = 8'd0;
        px_i[8].a_we   = 1'b1;
    end
end

/////////////////////////////  68000 read data  /////////////////////////////

always_comb begin
    din = 16'hFFFF;
    ok  = 1'b1;
    if (c_romx) begin
        din = rom_q;
        ok  = !rw || hit;
    end else if (c_blk) din = {px_o[1].a_q, px_o[2].a_q};
    else if (c_ddr) begin
        din = hr_w;
        ok  = rw ? dr_hit && st == R_RUN : wdone;
    end else if (c_fgx) din = {px_o[3].a_q, px_o[4].a_q};
    else if (c_ext) din = {px_o[5].a_q, px_o[6].a_q};
    else if (c_reg && rsel == 7'h08) din = {8'hFF, okim6295_1_o.dout};
end

/////////////////////////////  Z80 music pages, voice ADPCM  /////////////////////////////

dd_plus_byte zpg
(
    .clk(clk), .reset(reset), .en(zpg_en), .addr(tk_pkg::PSND + {12'd0, zpg_a}), .q(zpg_q), .ok(zpg_ok),
    .row_req(row_req[1]), .row_addr(row_addr[1]), .row_rdy(row_rdy[1]), .row_q(row_q)
);

wire [7:0] vox_d;
wire       vox_ok;
dd_plus_byte vox
(
    .clk(clk), .reset(reset), .en(okim6295_1_o.rom_rd), .addr(tk_pkg::PVOX + {8'd0, vbank, okim6295_1_o.rom_addr}),
    .q(vox_d), .ok(vox_ok),
    .row_req(row_req[2]), .row_addr(row_addr[2]), .row_rdy(row_rdy[2]), .row_q(row_q)
);
assign okim6295_1_i.reset    = reset;
assign okim6295_1_i.cen      = ce_oki;
assign okim6295_1_i.pin7     = 1'b1;
assign okim6295_1_i.vrst     = 1'b0;
assign okim6295_1_i.wr       = vwr && !vwr_q;
assign okim6295_1_i.din      = dout[7:0];
assign okim6295_1_i.rom_data = vox_d;
assign okim6295_1_i.rom_ok   = vox_ok;

endmodule

//============================================================================
//  dd_plus_byte - one byte of the DDR3 image: the 8-byte row holding it is kept until the address leaves it
//============================================================================
module dd_plus_byte
(
    input  logic        clk,
    input  logic        reset,
    input  logic        en,
    input  logic [28:0] addr,
    output logic  [7:0] q,
    output logic        ok,

    output logic        row_req,
    output logic [28:0] row_addr,
    input  logic        row_rdy,
    input  logic [63:0] row_q
);

logic [63:0] d;
logic [25:0] have, asked;
logic        v, pend;
logic  [8:0] hold;
assign ok = v && have == addr[28:3];
assign q  = d[{addr[2:0], 3'b000} +: 8];
always_ff @(posedge clk) begin
    row_req <= 1'b0;
    if (!hold[8]) hold <= hold + 9'd1;
    if (en && !ok && !pend && hold[8]) begin
        row_req  <= 1'b1;
        row_addr <= {addr[28:3], 3'b000};
        asked    <= addr[28:3];
        pend     <= 1'b1;
    end
    if (row_rdy && pend) begin
        d    <= row_q;
        have <= asked;
        v    <= 1'b1;
        pend <= 1'b0;
    end
    if (reset) begin
        v       <= 1'b0;
        pend    <= 1'b0;
        hold    <= '0;
        row_req <= 1'b0;
    end
end

endmodule
