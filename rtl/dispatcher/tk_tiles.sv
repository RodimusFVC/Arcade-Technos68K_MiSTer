//============================================================================
//  tk_tiles - the tile layers of the TJ-002 / TJ-004 boards: two 16x16 layers and an 8x8 text layer, graphics in DDR3
//  Copyright (C) 2026 Rodimus
//
//  start = first clock of a line: line `line` is drawn into line buffer `bank`, lower layer, upper layer, text.
//  The loader walks the tiles in that order, compares each one's cache tag, loads what is missing and queues the tile for
//  the drawer; a second pass loads the band that follows. A graphics row (8 bytes) holds 4 lines of 8 pixels in 2 planes, or
//  8 lines of 2 text pixels, so each band serves 4 (text: 8) lines.
//  Caches: c_a[13:12] = 0 layer A, 1 layer B, 2 text (4K each: band, column, row, byte; row 6 = tag); 3 = text tags.
//  Line buffer word: {text, hides sprites, palette index}.
//============================================================================
module tk_tiles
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

    output logic [12:0] map_a,
    input  logic [15:0] map_q,
    output logic [11:0] txt_a,
    input  logic  [7:0] txt_q,

    output logic [13:0] ca_a,           // loader port
    output logic  [7:0] ca_d,
    output logic        ca_we,
    input  logic  [7:0] ca_q,
    output logic [13:0] cb_a,           // drawer port
    input  logic  [7:0] cb_q,

    output logic  [9:0] lw_a,
    output logic [15:0] lw_d,
    output logic        lw_we
);

localparam logic [1:0] LA = 2'd0, LB = 2'd1, LT = 2'd2;

// ------------------------------------------------------------------ loader
typedef enum logic [2:0] { L_IDLE, L_READ, L_WAIT, L_CMP, L_LOAD, L_TAG, L_PUSH } ls_t;
ls_t        ls;
typedef enum logic [1:0] { D_IDLE, D_READ, D_WAIT, D_DRAW } ds_t;
ds_t        ds;                         // drawer
logic       pre;
logic [1:0] step, n;
logic [5:0] slot;
logic [1:0] lay;
wire  [1:0] lay_s = step == 2'd2 ? LT : (step[0] ^ v.bot_a) ? LA : LB;
wire        t     = lay == LT;
wire  [8:0] sx    = lay == LA ? v.sxa : v.sxb;
wire  [8:0] sy    = t ? 9'd0 : lay == LA ? v.sya : v.syb;
wire  [8:0] my0   = sy + {1'b0, line};
wire  [8:0] dstep = t ? 9'd8 : 9'd4;
wire  [8:0] my    = !pre ? my0 : v.flip ? my0 - dstep : my0 + dstep;
wire  [5:0] col   = t ? slot : {1'b0, sx[8:4] + slot[4:0]};
wire        band  = t ? my[3] : my[2];

logic [15:0] w0, w1;
logic [23:0] tag;
wire  [13:0] code = t         ? {2'b00, w1[3:0], w0[7:0]} :
                    lay == LB ? {1'b0, v.tileb & ~v.wf & ~v.sf, w0[11:0]} :
                                {w1[13] & v.sf, w1[12] & ~v.wf, w1[11:0]};
wire         fx   = lay == LA && w0[6];
wire         fyf  = lay == LA && w0[7];
wire   [3:0] fy   = my[3:0] ^ {4{fyf}};
wire   [4:0] pal  = t ? {1'b0, w1[7:4]} : lay == LB ? {1'b0, w0[15:12]} : {w0[4] & v.sf, w0[3:0]};
wire  [23:0] want = {8'h5A, t ? 2'd0 : fy[3:2], code};

assign map_a = lay == LA ? {2'b00, my[8:4], col[4:0], n[0]} : {3'b100, my[8:4], col[4:0]};
assign txt_a = {my[7:3], col, n[0]};

logic  [2:0] asked, done;               // rows of the tile being loaded
logic  [2:0] have;                      // rows received, not yet written
(* ramstyle = "logic" *) logic [63:0] rb [0:3];
logic  [1:0] rbw, rbr;
logic  [2:0] wb;
logic        waitg;
logic  [3:0] outst, kill;
wire         rdy   = rr_rdy && kill == 4'd0;
wire   [2:0] nrows = t || !v.sf ? 3'd4 : 3'd6;
wire  [24:0] frac  = v.sf ? 25'h0100000 : v.wf ? 25'h0040000 : 25'h0080000;
wire   [1:0] pg    = asked[2:1];
wire  [24:0] ra_t  = 25'h0120000 + {8'd0, code[11:0], asked[1:0], 3'b000};
wire  [24:0] ra_g  = 25'h0200000 + {5'd0, code, asked[0], fy[3:2], 3'b000} + (pg[0] ? frac : 25'd0) + (pg[1] ? {frac[23:0], 1'b0} : 25'd0);

wire  [13:0] tag_a = t ? {2'd3, 3'd0, band, col, n} : {lay, band, col[4:0], 3'd6, 1'b0, n};
wire  [13:0] row_a = t ? {2'd2, band, col, done[1:0], wb} : {lay, band, col[4:0], done, wb};
wire   [7:0] rbyte = rb[rbr][{wb, 3'b000} +: 8];
always_comb begin
    ca_a  = tag_a;
    ca_d  = n == 2'd0 ? want[7:0] : n == 2'd1 ? want[15:8] : want[23:16];
    ca_we = ls == L_TAG;
    if (ls == L_LOAD) begin
        ca_a  = row_a;
        ca_d  = rbyte;
        ca_we = have != 3'd0;
    end
end

logic [1:0] n1, n2;
logic       rd1, rd2;
wire        last_slot = slot == (t ? 6'd39 : 6'd20);
wire        last_step = step == (v.text ? 2'd2 : 2'd1);

// ------------------------------------------------------------------ queue to the drawer
localparam int QW = 2 + 6 + 6 + 1 + 1 + 3 + 5 + 1;
(* ramstyle = "logic" *) logic [QW-1:0] q [0:7];
logic  [2:0] qw, qr;
logic  [3:0] qn;
logic        qpush, qpop;
assign qpush = ls == L_PUSH && !pre && !qn[3];
wire   [2:0] ln = t ? my[2:0] : {1'b0, fy[1:0]};

always_ff @(posedge clk) begin
    rr_req <= 1'b0;
    late   <= 1'b0;
    n1     <= n;
    n2     <= n1;
    rd1    <= ls == L_READ;
    rd2    <= rd1;
    outst  <= outst + 4'(rr_req) - 4'(rr_rdy);
    if (rr_rdy && kill != 4'd0) kill <= kill - 4'd1;
    if (rr_gnt) waitg <= 1'b0;
    if (rd1) begin
        case (n1)
            2'd0:    begin tag[7:0]   <= ca_q; w0 <= t ? {8'd0, txt_q} : map_q; end
            2'd1:    begin tag[15:8]  <= ca_q; w1 <= t ? {8'd0, txt_q} : map_q; end
            default: tag[23:16] <= ca_q;
        endcase
    end
    if (rdy) begin
        rb[rbw] <= rr_q;
        rbw     <= rbw + 2'd1;
    end

    case (ls)
        L_READ: begin
            n <= n + 2'd1;
            if (n == 2'd2) ls <= L_WAIT;
        end
        L_WAIT: ls <= L_CMP;
        L_CMP: begin
            n     <= '0;
            asked <= '0;
            done  <= '0;
            have  <= '0;
            wb    <= '0;
            rbw   <= '0;
            rbr   <= '0;
            ls    <= tag == want ? L_PUSH : L_LOAD;
        end
        L_LOAD: begin
            if (asked != nrows && !waitg && !rr_req && (asked - done) < 3'd4) begin
                rr_req  <= 1'b1;
                waitg   <= 1'b1;
                rr_addr <= t ? ra_t : ra_g;
                asked   <= asked + 3'd1;
            end
            if (have != 3'd0) begin
                wb <= wb + 3'd1;
                if (wb == 3'd7) begin
                    rbr  <= rbr + 2'd1;
                    done <= done + 3'd1;
                    if (done + 3'd1 == nrows) ls <= L_TAG;
                end
            end
            have <= have + 3'(rdy) - 3'(have != 3'd0 && wb == 3'd7);
        end
        L_TAG: begin
            n <= n + 2'd1;
            if (n == 2'd2) begin
                n  <= '0;
                ls <= L_PUSH;
            end
        end
        L_PUSH: if (pre || !qn[3]) begin
            ls <= L_READ;
            if (!last_slot) slot <= slot + 6'd1;
            else begin
                slot <= '0;
                if (!last_step) begin
                    step <= step + 2'd1;
                    lay  <= step == 2'd1 ? LT : v.bot_a ? LB : LA;
                end else if (!pre) begin
                    pre  <= 1'b1;
                    step <= '0;
                    lay  <= v.bot_a ? LA : LB;
                end else ls <= L_IDLE;
            end
        end
        default: ;
    endcase

    if (start) begin
        late <= (ls != L_IDLE && !pre) || qn != 4'd0 || ds != D_IDLE;
        ls   <= L_READ;
        pre  <= 1'b0;
        step <= '0;
        lay  <= v.bot_a ? LA : LB;
        slot <= '0;
        n    <= '0;
        rd1  <= 1'b0;
        kill <= outst + 4'(rr_req) - 4'(rr_rdy);
        rr_req <= 1'b0;
        if (!waitg) waitg <= 1'b0;
    end
    if (reset) begin
        ls    <= L_IDLE;
        waitg <= 1'b0;
        outst <= '0;
        kill  <= '0;
    end
end

// ------------------------------------------------------------------ drawer
logic  [3:0] k, k1, cnt;
logic        kv1;
logic [95:0] px;
wire [QW-1:0] h = q[qr];
wire   [1:0] h_lay;
wire   [5:0] h_slot, h_col;
wire         h_band, h_fx, h_up;
wire   [2:0] h_ln;
wire   [4:0] h_pal;
assign {h_lay, h_slot, h_col, h_band, h_fx, h_ln, h_pal, h_up} = h;
wire         ht    = h_lay == LT;
wire         six   = v.sf && !ht;
wire   [3:0] klast = ht ? 4'd3 : six ? 4'd11 : 4'd7;
// byte k of a tile line: {plane pair, half, byte}
assign cb_a = ht ? {2'd2, h_band, h_col, k[1:0], h_ln} : {h_lay, h_band, h_col[4:0], k[3:1], h_ln[1:0], k[0]};

wire   [3:0] pn  = h_fx ? ~cnt : cnt;
wire   [2:0] bn  = ~pn[2:0];
wire   [7:0] tb  = px[{2'b00, cnt[2:1], 3'b000} +: 8];
wire   [3:0] tp  = cnt[0] ? {tb[7], tb[5], tb[3], tb[1]} : {tb[6], tb[4], tb[2], tb[0]};
wire   [7:0] g0b = px[{2'b00, pn[3], 1'b0, 3'b000} +: 8];
wire   [7:0] g0t = px[{2'b00, pn[3], 1'b1, 3'b000} +: 8];
wire   [7:0] g1b = px[{2'b01, pn[3], 1'b0, 3'b000} +: 8];
wire   [7:0] g1t = px[{2'b01, pn[3], 1'b1, 3'b000} +: 8];
wire   [7:0] g2b = px[{2'b10, pn[3], 1'b0, 3'b000} +: 8];
wire   [7:0] g2t = px[{2'b10, pn[3], 1'b1, 3'b000} +: 8];
wire   [3:0] p4  = {g0t[bn], g0b[bn], g1t[bn], g1b[bn]};
wire   [5:0] p6  = {p4, g2t[bn], g2b[bn]};
wire   [8:0] h_sx = h_lay == LA ? v.sxa : v.sxb;
wire   [9:0] x   = ht ? {1'b0, h_slot, cnt[2:0]} : {h_slot, cnt} - {6'd0, h_sx[3:0]};
wire         opq = ht ? tp != 4'd0 : six ? p6 != 6'd0 : p4 != 4'd0;
logic [13:0] idx;
always_comb begin
    if (ht)              idx = v.sf ? {4'd0, h_pal[3:0], 2'b00, tp} : {6'd0, h_pal[3:0], tp};
    else if (v.sf)       idx = h_lay == LB ? {4'b1100, h_pal[3:0], p6} : {2'b10, h_pal[4], 1'b0, h_pal[3:0], p6};
    else if (v.wf)       idx = {h_lay == LA ? 6'b010000 : 6'b001100, h_pal[3:0], p4};
    else                 idx = {h_lay == LA ? 6'b000001 : 6'b000010, h_pal[3:0], p4};
end
assign lw_a  = {bank, x[8:0]};
assign lw_d  = {ht, h_up && v.top_f, idx};
assign lw_we = ds == D_DRAW && x < 10'd320 && (opq || (!ht && !h_up));
assign qpop  = ds == D_DRAW && cnt == (ht ? 4'd7 : 4'd15);

always_ff @(posedge clk) begin
    k1  <= k;
    kv1 <= ds == D_READ;
    if (kv1) px[{k1, 3'b000} +: 8] <= cb_q;
    if (qpush) begin
        q[qw] <= {lay, slot, col, band, fx, ln, pal, step == 2'd1};
        qw    <= qw + 3'd1;
    end
    if (qpop) qr <= qr + 3'd1;
    qn <= qn + 4'(qpush) - 4'(qpop);
    case (ds)
        D_IDLE: if (qn != 4'd0) begin ds <= D_READ; k <= '0; end
        D_READ: begin
            k <= k + 4'd1;
            if (k == klast) ds <= D_WAIT;
        end
        D_WAIT: begin
            cnt <= '0;
            ds  <= D_DRAW;
        end
        default: begin
            cnt <= cnt + 4'd1;
            if (qpop) ds <= D_IDLE;
        end
    endcase
    if (start || reset) begin
        ds  <= D_IDLE;
        qn  <= '0;
        qw  <= '0;
        qr  <= '0;
        kv1 <= 1'b0;
    end
end

endmodule
