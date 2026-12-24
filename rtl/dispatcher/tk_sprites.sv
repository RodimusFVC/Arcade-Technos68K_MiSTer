//============================================================================
//  tk_sprites - 16 x 16-128 sprites of the TJ-002 / TJ-004 boards, graphics in DDR3
//  Copyright (C) 2026 Rodimus
//
//  start = first clock of a line: the whole list is searched for line `line`; hits are drawn into line buffer `bank`,
//  later entries on top. Entry = 8 bytes (the low bytes of 8 words).
//  A graphics row (8 bytes) holds 2 lines of 8 pixels in 4 planes; Shadow Force's fifth plane is stored apart, 8 lines per row.
//  Line buffer word: {opaque, behind the upper layer, 2'b00, index}.
//============================================================================
module tk_sprites
(
    input  logic        clk,
    input  logic        reset,
    input  tk_pkg::vid_i_t v,

    input  logic        start,
    input  logic  [7:0] line,
    input  logic        bank,
    output logic        late,

    output logic        rr_req,
    output logic [24:0] rr_addr,
    input  logic        rr_gnt,
    input  logic        rr_rdy,
    input  logic [63:0] rr_q,

    output logic [11:0] la,
    input  logic  [7:0] lq,

    output logic  [9:0] lw_a,
    output logic [15:0] lw_d,
    output logic        lw_we,
    input  logic        lw_busy
);

// ------------------------------------------------------------------ list search
typedef enum logic [3:0] { S_IDLE, S_A0, S_A1, S_D0, S_HIT, S_R3, S_R4, S_R5, S_PUT } sc_t;
sc_t        sc;
logic [8:0] ent;
logic [7:0] b0, b1, b2, b3, b4, b5;
wire  [2:0] chain = v.sf ? b0[7:5] : b1[7:5];
wire        en    = v.sf ? b0[2] : b1[0];
wire        fx    = v.sf ? b0[4] : b1[4];
wire        fy    = v.sf ? b0[3] : b1[3];
wire  [8:0] y     = v.sf ? {b0[0], b1} : {b1[1], b0};
wire  [8:0] sx    = {v.sf ? b4[0] : b1[2], b5} + {7'd0, v.spr_x2, v.sf};
wire  [8:0] top   = 9'd240 - y - {2'd0, chain, 4'd0};
wire  [8:0] dy    = {1'b0, line} - top;
wire        hit   = en && !dy[8] && (!dy[7]) && dy[6:4] <= chain;
wire [15:0] num   = v.sf ? {b2, b3} : {b3[7] & v.wf, b3[6:0], b2};
wire  [2:0] cmask = v.sf ? 3'b111 : ~{chain[2], |chain[2:1], |chain};
wire  [2:0] tn    = !v.sf && fy ? dy[6:4] : chain - dy[6:4];
wire [15:0] code  = {num[15:3], num[2:0] & cmask} + {13'd0, tn};
wire  [5:0] pal   = v.sf ? {b4[5], 1'b0, b4[4:1]} : {2'b00, b4[3:0]};
wire        pri   = !v.sf || b4[6];
wire  [8:0] last  = v.big ? 9'd511 : 9'd255;

localparam int PW = 16 + 4 + 9 + 1 + 6 + 1;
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
                sc  <= ent == last ? S_IDLE : S_A0;
            end
        end
        S_R3:   begin b3 <= lq; la <= {ent, 3'd5}; sc <= S_R4; end
        S_R4:   begin b4 <= lq; sc <= S_R5; end
        S_R5:   begin b5 <= lq; sc <= S_PUT; end
        S_PUT:  if (!pn[3]) begin
            la  <= {ent + 9'd1, 3'd0};
            ent <= ent + 9'd1;
            sc  <= ent == last ? S_IDLE : S_A0;
        end
        default: ;
    endcase
    if (start) begin
        ent <= '0;
        la  <= '0;
        sc  <= S_A0;
    end
    if (reset) sc <= S_IDLE;
end

// ------------------------------------------------------------------ graphics rows: per 8 pixels one row, Shadow Force two
wire [PW-1:0] ph = pf[pr];
wire  [15:0] h_code;
wire   [3:0] h_fy;
wire   [8:0] h_x;
wire         h_fx, h_pri;
wire   [5:0] h_pal;
assign {h_code, h_fy, h_x, h_fx, h_pal, h_pri} = ph;
logic        half, p5;                  // the row being asked for
logic        waitg;
logic  [3:0] outst, kill;
wire   [8:0] gx   = h_x + {5'd0, half ^ h_fx, 3'b000};
wire         off  = gx >= 9'd320 && gx <= 9'd504;
wire         more = v.sf && !p5 && !off;
// groups of 8 pixels in flight: meta at request, planes at arrival
(* ramstyle = "logic" *) logic [19:0] mf [0:3];                  // {fx, line bits 2:0, x, colour, pri}
logic  [1:0] mw, mr, rw, rr;
logic  [2:0] cred, rn;                  // groups asked for and not drawn; groups complete
(* ramstyle = "logic" *) logic [39:0] rf_d [0:3];
logic [31:0] lanes;
logic        got4;
wire         rdy  = rr_rdy && kill == 4'd0;
wire         ask  = pn != 4'd0 && !waitg && !rr_req && (off || p5 || cred != 3'd4);
wire         step = ask && !more;
assign ppop = step && half;
wire  [19:0] mh   = mf[mr];
wire  [31:0] four = mh[16] ? rr_q[63:32] : rr_q[31:0];
wire   [7:0] fifth = rr_q[{mh[18:16], 3'b000} +: 8];
wire         done = rdy && (!v.sf || got4);
wire  [19:0] wm   = mf[rr];
wire  [39:0] wd   = rf_d[rr];
logic  [2:0] pc;
wire   [2:0] pb   = wm[19] ? pc : ~pc;
wire   [4:0] pix  = v.sf ? {wd[{3'd4, pb}], wd[{3'd3, pb}], wd[{3'd2, pb}], wd[{3'd1, pb}], wd[{3'd0, pb}]}
                         : {1'b0, wd[{3'd0, pb}], wd[{3'd1, pb}], wd[{3'd2, pb}], wd[{3'd3, pb}]};
wire   [8:0] wx   = wm[15:7] + {6'd0, pc};
wire         wbusy = rn != 3'd0;
assign lw_a  = {bank, wx};
assign lw_d  = {1'b1, wm[0], 2'b00, v.sf ? {wm[6:1], 1'b0, pix} : {4'd0, wm[4:1], pix[3:0]}};
assign lw_we = wbusy && wx < 9'd320 && pix != 5'd0;
wire         wstep = wbusy && !(lw_we && lw_busy);
wire         rpop  = wstep && pc == 3'd7;

always_ff @(posedge clk) begin
    rr_req <= 1'b0;
    late   <= 1'b0;
    outst  <= outst + 4'(rr_req) - 4'(rr_rdy);
    if (rr_rdy && kill != 4'd0) kill <= kill - 4'd1;
    if (rr_gnt) waitg <= 1'b0;
    if (ppush) begin
        pf[pw] <= {code, dy[3:0] ^ {4{fy}}, sx, fx, pal, pri};
        pw     <= pw + 3'd1;
    end
    if (ppop) pr <= pr + 3'd1;
    pn <= pn + 4'(ppush) - 4'(ppop);
    if (ask) begin
        if (!off) begin
            rr_req  <= 1'b1;
            waitg   <= 1'b1;
            rr_addr <= p5 ? 25'h1000000 + {4'd0, h_code, half, h_fy[3], 3'b000} : 25'h0800000 + {2'd0, h_code, half, h_fy[3:1], 3'b000};
            if (!p5) begin
                mf[mw] <= {h_fx, h_fy[2:0], gx, h_pal, h_pri};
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
            rf_d[rw] <= v.sf ? {fifth, lanes} : {8'd0, four};
            rw       <= rw + 2'd1;
            mr       <= mr + 2'd1;
            got4     <= 1'b0;
        end
    end
    rn   <= rn + 3'(done) - 3'(rpop);
    cred <= cred + 3'(ask && !off && !p5) - 3'(rpop);
    if (wstep) pc <= pc + 3'd1;
    if (rpop) rr <= rr + 2'd1;

    if (start || reset) begin
        late <= start && !reset && (sc != S_IDLE || pn != 4'd0 || cred != 3'd0);
        {pn, pw, pr, half, p5, mw, mr, rw, rr, cred, rn, got4, pc} <= '0;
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
