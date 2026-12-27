//============================================================================
//  tk_sprites - 16 x 16-128 sprites of the TJ-002 / TJ-004 boards, graphics in DDR3
//  Copyright (C) 2026 Rodimus
//
//  Line buffer word: {opaque, behind the upper layer, 2'b00, index}
//============================================================================
module tk_sprites
(
    input  logic        clk,
    input  logic        reset,
    input  tk_pkg::vid_i_t v,

    input  logic        start,
    input  logic  [8:0] line,
    input  logic        bank,
    output logic        late,

    output logic        rr_req,
    output logic [28:0] rr_addr,
    input  logic        rr_gnt,
    input  logic        rr_rdy,
    input  logic [63:0] rr_q,

    output logic [11:0] la,
    input  logic  [7:0] lq,
    output logic  [8:0] spe_a,
    input  logic [15:0] spe_q,

    output logic  [9:0] lw_a,
    output logic [15:0] lw_d,
    output logic        lw_we,
    input  logic        lw_busy
);

typedef enum logic [3:0] { S_IDLE, S_A0, S_A1, S_D0, S_HIT, S_R3, S_R4, S_R5, S_PUT, S_F } sc_t;
sc_t        sc;
logic [8:0] ent;
// wide camera: a line is 2736 clocks, not 3136, so the list is searched two clocks an entry (S_F: the two bytes the line test
// needs, read back to back); an entry on the line is then read in full by the states above
logic [8:0] fe;
logic       fp;
logic [3:0] fv;
wire  [8:0] fent = fe - 9'd2;
logic [7:0] b0, b1, b2, b3, b4, b5;
wire  [2:0] chain = v.sf ? b0[7:5] : b1[7:5];
wire        en    = v.sf ? b0[2] : b1[0];
wire        fx    = v.sf ? b0[4] : b1[4];
wire        fy    = v.sf ? b0[3] : b1[3];
wire  [8:0] y     = v.sf ? {b0[0], b1} : {b1[1], b0};
wire  [8:0] sx    = {v.sf ? b4[0] : b1[2], b5} + {7'd0, v.spr_x2, v.sf} - (v.crop ? 9'd32 : 9'd0);
wire  [8:0] xlim  = v.wide ? 9'd384 : 9'd320;
wire  [8:0] top   = 9'd240 - y - {2'd0, chain, 4'd0};
wire  [8:0] dy    = line - top;
wire        hit   = en && !dy[8] && (!dy[7]) && dy[6:4] <= chain;
wire [15:0] num   = v.sf ? {b2, b3} : {b3[7] & v.wf, b3[6:0], b2};
wire  [2:0] cmask = v.sf ? 3'b111 : ~{chain[2], |chain[2:1], |chain};
wire  [2:0] tn    = !v.sf && fy ? dy[6:4] : chain - dy[6:4];
wire [15:0] code  = {num[15:3], num[2:0] & cmask} + {13'd0, tn};
wire  [5:0] pal   = v.sf ? {b4[5], 1'b0, b4[4:1]} : {2'b00, b4[3:0]};
wire        pri   = !v.sf || b4[6];
wire  [8:0] last  = v.big ? 9'd511 : 9'd255;

// WrestleFest Plus: bank (0 = the board's own tiles) and palette (0 = the sprite's own) of this list entry
assign spe_a = ent;
wire  [7:0] xbank = v.plus ? spe_q[7:0] : 8'd0;
wire  [7:0] xpal  = v.plus ? spe_q[15:8] : 8'd0;

wire  [7:0] f_lo  = v.front[15:8];
wire  [7:0] f_hi  = v.front[7:0];
wire        xfr   = v.front != 16'd0 && xpal != 8'd0 && xpal >= f_lo && xpal <= f_hi && ((f_lo[2] ^ f_hi[2]) || !(xpal[2] ^ f_lo[2]));

localparam int PW = 16 + 4 + 9 + 1 + 6 + 1 + 17;
(* ramstyle = "logic" *) logic [PW-1:0] pf [0:7];
logic  [2:0] pw, pr;
logic  [3:0] pn;
wire         ppush = sc == S_PUT && !pn[3];
logic        ppop;

always_ff @(posedge clk) begin
    case (sc)
        S_A0:   begin la <= {ent, 3'd1}; sc <= S_A1; end
        S_A1:   begin b0 <= lq; la <= {ent, 3'd2}; sc <= S_D0; end
        S_D0:   begin b1 <= lq; la <= {ent, 3'd3}; sc <= S_HIT; end
        S_HIT: begin
            b2 <= lq;
            la <= {ent, 3'd4};
            sc <= S_R3;
            if (!hit) begin
                la  <= {ent + 9'd1, 3'd0};
                ent <= ent + 9'd1;
                sc  <= ent == last ? S_IDLE : v.wide ? S_F : S_A0;
                fe  <= ent + 9'd1;
                fp  <= 1'b0;
                fv  <= '0;
            end
        end
        S_F: begin
            la <= {fe, 2'b00, fp};
            fp <= !fp;
            fv <= {fv[2:0], 1'b1};
            if (fp) fe <= fe + 9'd1;
            if (fv[1]) begin
                if (!fp) b0 <= lq;
                else     b1 <= lq;
            end
            if (!fp && fv[3]) begin
                if (hit) begin
                    ent <= fent;
                    la  <= {fent, 3'd0};
                    sc  <= S_A0;
                end else if (fent == last) sc <= S_IDLE;
            end
        end
        S_R3:   begin b3 <= lq; la <= {ent, 3'd5}; sc <= S_R4; end
        S_R4:   begin b4 <= lq; sc <= S_R5; end
        S_R5:   begin b5 <= lq; sc <= S_PUT; end
        S_PUT:  if (!pn[3]) begin
            la  <= {ent + 9'd1, 3'd0};
            ent <= ent + 9'd1;
            sc  <= ent == last ? S_IDLE : v.wide ? S_F : S_A0;
            fe  <= ent + 9'd1;
            fp  <= 1'b0;
            fv  <= '0;
        end
        default: ;
    endcase
    if (start) begin
        ent <= '0;
        la  <= '0;
        sc  <= v.wide ? S_F : S_A0;
        fe  <= '0;
        fp  <= 1'b0;
        fv  <= '0;
    end
    if (reset) sc <= S_IDLE;
end

wire [PW-1:0] ph = pf[pr];
wire  [15:0] h_code;
wire   [3:0] h_fy;
wire   [8:0] h_x;
wire         h_fx, h_pri;
wire   [5:0] h_pal;
wire   [7:0] h_xb, h_xp;
wire         h_fr;
assign {h_fr, h_xb, h_xp, h_code, h_fy, h_x, h_fx, h_pal, h_pri} = ph;
wire   [7:0] h_bm = h_xb - 8'd1;
logic        half, p5;
logic        waitg;
logic  [3:0] outst, kill;
wire   [8:0] gx   = h_x + {5'd0, half ^ h_fx, 3'b000};
wire         off  = gx >= xlim && gx <= 9'd504;
wire         more = v.sf && !p5 && !off;
(* ramstyle = "logic" *) logic [30:0] mf [0:3];
logic  [1:0] mw, mr, rw, rr;
logic  [2:0] cred, rn;
(* ramstyle = "logic" *) logic [39:0] rf_d [0:3];
logic [31:0] lanes;
logic        got4;
wire         rdy  = rr_rdy && kill == 4'd0;
wire         ask  = pn != 4'd0 && !waitg && !rr_req && (off || p5 || cred != 3'd4);
wire         step = ask && !more;
assign ppop = step && half;
wire  [30:0] mh   = mf[mr];
wire  [31:0] four = mh[16] ? rr_q[63:32] : rr_q[31:0];
// packed tiles: a row is 16 dots, 4 bits each, left dot in the high nibble; turned into the four bit lanes of the board's own format
wire  [31:0] pk   = mh[28] ? rr_q[63:32] : rr_q[31:0];
function automatic logic [31:0] lanes_of(input logic [31:0] d);
    logic [31:0] r;
    logic  [3:0] nib;
    for (int i = 0; i < 8; i = i + 1) begin
        nib = i[0] ? d[{i[2:1], 3'b000} +: 4] : d[{i[2:1], 3'b100} +: 4];
        r[7 - i]      = nib[3];
        r[8 + 7 - i]  = nib[2];
        r[16 + 7 - i] = nib[1];
        r[24 + 7 - i] = nib[0];
    end
    return r;
endfunction
wire   [7:0] fifth = rr_q[{mh[18:16], 3'b000} +: 8];
wire         done = rdy && (!v.sf || got4);
wire  [30:0] wm   = mf[rr];
wire  [39:0] wd   = rf_d[rr];
logic  [2:0] pc;
wire   [2:0] pb   = wm[19] ? pc : ~pc;
wire   [4:0] pix  = v.sf ? {wd[{3'd4, pb}], wd[{3'd3, pb}], wd[{3'd2, pb}], wd[{3'd1, pb}], wd[{3'd0, pb}]}
                         : {1'b0, wd[{3'd0, pb}], wd[{3'd1, pb}], wd[{3'd2, pb}], wd[{3'd3, pb}]};
wire   [8:0] wx   = wm[15:7] + {6'd0, pc};
wire         wbusy = rn != 3'd0;
assign lw_a  = {bank, wx};
// a front sprite is over the upper layer and over every other sprite: its dots are marked, later sprites leave them
logic [383:0] fmask;
wire         fhid = !wm[30] && fmask[wx < 9'd384 ? wx : 9'd0];
assign lw_d  = {1'b1, wm[0] && !wm[30], 1'b0, wm[27:20] != 8'd0, v.sf ? {wm[6:1], 1'b0, pix} : wm[27:20] != 8'd0 ? {wm[27:20], pix[3:0]} : {4'd0, wm[4:1], pix[3:0]}};
assign lw_we = wbusy && wx < xlim && pix != 5'd0 && !fhid;
wire         wstep = wbusy && !(lw_we && lw_busy);
wire         rpop  = wstep && pc == 3'd7;

always_ff @(posedge clk) begin
    rr_req <= 1'b0;
    late   <= 1'b0;
    outst  <= outst + 4'(rr_req) - 4'(rr_rdy);
    if (rr_rdy && kill != 4'd0) kill <= kill - 4'd1;
    if (rr_gnt) waitg <= 1'b0;
    if (ppush) begin
        pf[pw] <= {xfr, xbank, xpal, code, dy[3:0] ^ {4{fy}}, sx, fx, pal, pri};
        pw     <= pw + 3'd1;
    end
    if (ppop) pr <= pr + 3'd1;
    pn <= pn + 4'(ppush) - 4'(ppop);
    if (ask) begin
        if (!off) begin
            rr_req  <= 1'b1;
            waitg   <= 1'b1;
            rr_addr <= h_xb != 8'd0 ? tk_pkg::PSPR + {1'b0, h_bm[4:0], h_code, h_fy, 3'b000} : tk_pkg::IDX0 + {4'd0, p5 ? 25'h1000000 + {4'd0, h_code, half, h_fy[3], 3'b000} : 25'h0800000 + {2'd0, h_code, half, h_fy[3:1], 3'b000}};
            if (!p5) begin
                mf[mw] <= {h_fr, h_xb != 8'd0, half, h_xp, h_fx, h_fy[2:0], gx, h_pal, h_pri};
                mw     <= mw + 2'd1;
            end
        end
        p5 <= more;
        if (step) half <= !half;
    end
    if (rdy) begin
        if (v.sf && !got4) begin
            lanes <= four;
            got4  <= 1'b1;
        end else begin
            rf_d[rw] <= v.sf ? {fifth, lanes} : {8'd0, mh[29] ? lanes_of(pk) : four};
            rw       <= rw + 2'd1;
            mr       <= mr + 2'd1;
            got4     <= 1'b0;
        end
    end
    rn   <= rn + 3'(done) - 3'(rpop);
    cred <= cred + 3'(ask && !off && !p5) - 3'(rpop);
    if (wstep) pc <= pc + 3'd1;
    if (lw_we && !lw_busy && wm[30]) fmask[wx] <= 1'b1;
    if (rpop) rr <= rr + 2'd1;

    if (start || reset) begin
        late <= start && !reset && (sc != S_IDLE || pn != 4'd0 || cred != 3'd0);
        {pn, pw, pr, half, p5, mw, mr, rw, rr, cred, rn, got4, pc} <= '0;
        fmask  <= '0;
        kill   <= outst + 4'(rr_req) - 4'(rr_rdy);
        rr_req <= 1'b0;
        if (ask) waitg <= 1'b0;
    end
    if (reset) begin
        waitg <= 1'b0;
        outst <= '0;
        kill  <= '0;
    end
end

endmodule
