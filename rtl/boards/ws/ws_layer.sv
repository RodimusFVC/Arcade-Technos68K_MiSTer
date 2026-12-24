//============================================================================
//  ws_layer - one tile layer (8x8 text or 16x16 background) of WWF Superstars, graphics in DDR3
//  Copyright (C) 2026 Rodimus
//
//  Works on port B of 8K of RAM pool (the CPU owns port A of the tile RAM):
//    0000-07FF tile RAM   0800-0FFF graphics cache   1000-107F cache tags   1400-15FF two line buffers
//  start = first clock of a line: draws map line `line` into buffer `wbank` while the other buffer is shown. An 8-byte
//  graphics row holds one tile column strip for 8 (text) or 4 (background) lines; the cache keeps two such bands per
//  tile column, checked by tag, and the spare time of each line loads the band after the next.
//============================================================================
module ws_layer
(
    input  logic        clk,
    input  logic        reset,
    input  logic        en,
    input  logic        text,           // 1 = 8x8 text, 0 = 16x16 background
    input  logic [24:0] base,

    input  logic        start,
    input  logic        up,             // the next lines go down in number (flip)
    input  logic  [7:0] line,
    input  logic  [8:0] sx, sy,
    input  logic        wbank,
    input  logic        dslot,          // this clock's port access belongs to the display
    input  logic  [7:0] dx,
    output logic  [7:0] dpix,

    output logic        late,           // the previous line was not finished at start

    output logic        rr_req,
    output logic [24:0] rr_addr,
    input  logic        rr_gnt,
    input  logic        rr_rdy,
    input  logic [63:0] rr_q,

    output logic [12:0] ra,
    output logic  [7:0] rd,
    output logic        rwe,
    input  logic  [7:0] rq
);

typedef enum logic [2:0] { IDLE, LOOK, LOOKW, CMP, MISS, READ, READW, DRAW } st_t;
st_t st;

logic        pre;                       // prefetch pass
logic  [5:0] slot;
logic  [2:0] n;
logic  [3:0] left;                      // tiles the prefetch pass may still load on this line
logic  [8:0] my;
logic  [7:0] attr, code, tag0, tag1;
logic [63:0] px;
logic  [4:0] cnt;
logic  [8:0] wx;

wire   [8:0] my_line = (text ? 9'd0 : sy) + {1'b0, line};
wire   [8:0] my_pre  = text ? (up ? my_line - 9'd8 : my_line + 9'd8) : (up ? my_line - 9'd4 : my_line + 9'd4);
wire   [4:0] col     = text ? slot[4:0] : sx[8:4] + slot[4:0];
wire         par     = text ? my[3] : my[2];
wire   [9:0] idx     = text ? {my[7:3], col} : {my[8], col[4], my[7:4], col[3:0]};
wire  [10:0] a_attr  = {idx, 1'b0};
wire  [10:0] a_code  = {idx, 1'b1};
wire  [11:0] tcode   = {attr[3:0], code};
wire         flipx   = !text && attr[7];
wire   [3:0] fy      = my[3:0];
wire   [1:0] fband   = text ? 2'd0 : fy[3:2];
wire  [15:0] tag     = {2'b10, fband, tcode};
wire   [3:0] colour  = text ? attr[7:4] : {1'b0, attr[6:4]};

// graphics rows of the tile being loaded: two asked for ahead, written to the cache byte by byte
logic  [2:0] asked, got;
logic  [1:0] wcol;
logic  [2:0] wbyte;
logic  [1:0] bv;
logic [63:0] b0, b1;
logic        waitg;
logic  [2:0] kill, outst;
wire         rdy = rr_rdy && kill == 3'd0;

wire   [7:0] fb = b0[{wbyte, 3'b000} +: 8];

// pixel cnt of the tile
wire  [3:0] pxn = text ? {1'b0, cnt[2:0]} : (flipx ? ~cnt[3:0] : cnt[3:0]);
wire  [7:0] tb  = px[{1'b0, pxn[2:1], 3'b000} +: 8];
wire  [7:0] l0  = px[{pxn[3:2], 1'b0, 3'b000} +: 8];
wire  [7:0] l1  = px[{pxn[3:2], 1'b1, 3'b000} +: 8];
wire  [3:0] pix = text ? (pxn[0] ? {tb[7], tb[5], tb[3], tb[1]} : {tb[6], tb[4], tb[2], tb[0]})
                       : {l1[{1'b1, pxn[1:0]}], l1[{1'b0, pxn[1:0]}], l0[{1'b1, pxn[1:0]}], l0[{1'b0, pxn[1:0]}]};

// port B: the display's slot first, then one engine access per clock
logic [12:0] ea;
logic        ewe, erd;
logic  [7:0] ed;
always_comb begin
    ea  = '0;
    ed  = '0;
    ewe = 1'b0;
    erd = 1'b0;
    case (st)
        LOOK: begin
            erd = 1'b1;
            case (n[1:0])
                2'd0:    ea = {2'b00, a_attr};
                2'd1:    ea = {2'b00, a_code};
                2'd2:    ea = {6'b100000, par, col, 1'b0};
                default: ea = {6'b100000, par, col, 1'b1};
            endcase
        end
        MISS: begin
            ewe = bv[0] || got == 3'd4;
            ea  = got == 3'd4 ? {6'b100000, par, col, wbyte[0]} : {2'b01, par, col, wcol, wbyte};
            ed  = got == 3'd4 ? (wbyte[0] ? tag[7:0] : tag[15:8]) : fb;
        end
        READ: begin
            erd = 1'b1;
            ea  = {2'b01, par, col, text ? n[1:0] : n[2:1], text ? my[2:0] : {fy[1:0], n[0]}};
        end
        DRAW: begin
            ewe = !wx[8];
            ea  = {4'b1010, wbank, wx[7:0]};
            ed  = {colour, pix};
        end
        default: ;
    endcase
end
assign ra  = dslot ? {4'b1010, ~wbank, dx} : ea;
assign rd  = ed;
assign rwe = ewe && !dslot;
wire go = !dslot;

// read data comes back two clocks after its issue: ra is registered in the RAM, rq is taken the clock after
logic       rv1;
logic [2:0] rn1;
logic       dv1;
always_ff @(posedge clk) begin
    rv1 <= erd && go;
    rn1 <= n;
    dv1 <= dslot;
    if (dv1) dpix <= rq;
end

wire  [5:0] last = text ? 6'd31 : 6'd16;

always_ff @(posedge clk) begin
    rr_req <= 1'b0;
    late   <= 1'b0;
    outst  <= outst + 3'(rr_req) - 3'(rr_rdy);
    if (rr_rdy && kill != 3'd0) kill <= kill - 3'd1;
    if (rr_gnt) waitg <= 1'b0;

    if (rv1) begin
        if (st == LOOK || st == LOOKW) begin
            case (rn1[1:0])
                2'd0:    attr <= rq;
                2'd1:    code <= rq;
                2'd2:    tag0 <= rq;
                default: tag1 <= rq;
            endcase
        end else px[{rn1, 3'b000} +: 8] <= rq;
    end

    case (st)
        LOOK: if (go) begin
            n <= n + 3'd1;
            if (n[1:0] == 2'd3) st <= LOOKW;
        end
        LOOKW: if (!rv1) st <= CMP;
        CMP: begin
            n     <= '0;
            asked <= '0;
            got   <= '0;
            wcol  <= '0;
            wbyte <= '0;
            if ({tag0, tag1} != tag) begin
                if (pre && left == 4'd0) st <= IDLE;
                else begin
                    st <= MISS;
                    if (pre) left <= left - 4'd1;
                end
            end
            else if (pre) next_slot();
            else st <= READ;
        end
        MISS: begin
            if (asked < 3'd4 && !waitg && !rr_req && (asked - got) < 3'd2) begin
                rr_req  <= 1'b1;
                waitg   <= 1'b1;
                rr_addr <= base + (text ? {8'd0, tcode, asked[1:0], 3'b000} : {6'd0, tcode, asked[1:0], fband, 3'b000});
                asked   <= asked + 3'd1;
            end
            if (rdy) begin
                if (!bv[0] || (bv == 2'b01 && go && wbyte == 3'd7)) b0 <= rr_q; else b1 <= rr_q;
            end
            if (go && ewe) begin
                wbyte <= wbyte + 3'd1;
                if (got == 3'd4) begin
                    if (wbyte[0]) begin
                        wbyte <= '0;
                        if (pre) next_slot(); else st <= READ;
                    end
                end
                else if (wbyte == 3'd7) begin
                    got  <= got + 3'd1;
                    wcol <= wcol + 2'd1;
                    if (bv[1]) b0 <= b1;
                end
            end
            case ({rdy, go && bv[0] && got != 3'd4 && wbyte == 3'd7})
                2'b10:   bv <= {bv[0], 1'b1};
                2'b01:   bv <= {1'b0, bv[1]};
                default: ;
            endcase
        end
        READ: if (go) begin
            n <= n + 3'd1;
            if (n == (text ? 3'd3 : 3'd7)) st <= READW;
        end
        READW: begin
            cnt <= '0;
            wx  <= text ? {1'b0, slot[4:0], 3'b000} : {slot[4:0], 4'd0} - {5'd0, sx[3:0]};
            if (!rv1) st <= DRAW;
        end
        DRAW: if (go) begin
            cnt <= cnt + 5'd1;
            wx  <= wx + 9'd1;
            if (cnt == (text ? 5'd7 : 5'd15)) next_slot();
        end
        default: ;
    endcase

    if (start) begin
        late  <= st != IDLE && !pre;
        st    <= en ? LOOK : IDLE;
        pre   <= 1'b0;
        slot  <= '0;
        n     <= '0;
        bv    <= '0;
        my    <= my_line;
        left  <= 4'd6;
        kill  <= outst + 3'(rr_req) - 3'(rr_rdy);
    end
    if (reset) begin
        st    <= IDLE;
        waitg <= 1'b0;
        kill  <= '0;
        outst <= '0;
        bv    <= '0;
    end
end

task automatic next_slot();
    n <= '0;
    if (slot != last) begin
        slot <= slot + 6'd1;
        st   <= LOOK;
    end else if (!pre) begin
        pre  <= 1'b1;
        slot <= '0;
        my   <= my_pre;
        st   <= LOOK;
    end else st <= IDLE;
endtask

endmodule
