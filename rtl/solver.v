`default_nettype none

module solver (
  input  wire               clk,
  input  wire               rst,
  input  wire               cfg_we,
  input  wire        [5:0]  cfg_addr,
  input  wire        [31:0] cfg_data,
  input  wire               start,
  input  wire        [5:0]  head,
  output wire        [8:0]  hist_addr,
  input  wire        [38:0] hist_data,
  output reg                done,
  output reg                res_valid,
  output reg         [2:0]  res_string,
  output reg  signed [15:0] res_cents,
  output reg         [5:0]  res_level
);
  localparam WINDOW = 40;
  localparam CMAX = 32767;
  localparam RMAX = 32767;
  localparam WBITS = 28;

  localparam IDLE = 4'd0, EMIN = 4'd1, ACC = 4'd2, OPS = 4'd3, RES = 4'd4, NEXT = 4'd5, COMB = 4'd6,
             COPS = 4'd7, EMIT = 4'd8, ALIGN = 4'd9, SCALE = 4'd10, WIDE = 4'd11, LENGTH = 4'd12;

  reg [23:0] scale   [0:11];
  reg [3:0]  hweight [0:11];

  reg [3:0] state;
  reg [2:0] s;
  reg       h;
  reg [6:0] k;
  reg [3:0] op;
  reg       wait_op;

  wire [3:0] ch  = {s, h};
  wire [6:0] sum = {1'b0, head} + k;
  wire [6:0] pos = sum >= 7'd40 ? sum - 7'd40 : sum;
  assign hist_addr = {5'd0, ch} * 9'd40 + {2'd0, pos};

  reg        [5:0]  emin;
  reg        [23:0] p0;
  reg               p_valid, a_valid, b_valid, c_valid, d_valid, e_valid, f_valid, g_valid;
  reg        [8:0]  pr;
  reg signed [7:0]  pt;
  reg signed [23:0] py;
  reg        [17:0] w, wb, wc, wd, we, wf;
  reg signed [7:0]  t, tb;
  reg signed [23:0] y, yb, yc;
  reg signed [25:0] wtb;
  reg signed [55:0] mq;
  reg signed [48:0] ed;
  reg signed [15:0] ce;
  reg        [29:0] rr;
  reg        [47:0] wr;

  reg        [25:0] s0;
  reg signed [31:0] s1;
  reg        [35:0] s2;
  reg signed [49:0] sy;
  reg signed [53:0] sty;
  reg        [55:0] chi;

  reg signed [95:0] prod;
  reg signed [95:0] numr, anum, denr;
  reg signed [47:0] q, icpt;
  reg        [95:0] wfull [0:1];
  reg signed [15:0] cents [0:1];
  reg        [5:0]  ex    [0:1];
  reg        [27:0] w0, w1;
  reg        [95:0] wa0, wa1;
  reg        [6:0]  lsh, blen;
  reg        [95:0] wmax;
  reg        [5:0]  emix;

  reg                mul_start;
  reg signed [39:0]  mul_a;
  reg signed [55:0]  mul_b;
  wire               mul_done;
  wire signed [95:0] mul_p;

  reg                div_start;
  reg signed [95:0]  div_n;
  reg signed [67:0]  div_d;
  wire               div_done;
  wire signed [95:0] div_q;

  seq_mul #(.WA(40), .WB(56)) mul (
    .clk(clk), .rst(rst), .start(mul_start), .a(mul_a), .b(mul_b), .done(mul_done), .p(mul_p)
  );

  seq_div #(.WN(96), .WD(68)) div (
    .clk(clk), .rst(rst), .start(div_start), .n(div_n), .d(div_d), .done(div_done), .q(div_q)
  );

  function [6:0] bit_length;
    input [95:0] v;
    integer b;
    begin
      bit_length = 7'd0;
      for (b = 0; b < 96; b = b + 1)
        if (v[b]) bit_length = b[6:0] + 7'd1;
    end
  endfunction

  wire [8:0]  r_full = hist_data[14:6];
  wire [5:0]  e_k    = hist_data[5:0];
  wire [5:0]  sh     = e_k - emin;
  wire [8:0]  r      = sh > 6'd8 ? 9'd0 : r_full >> sh;
  wire [23:0] dy     = hist_data[38:15] - p0;

  wire signed [18:0] ws  = {1'b0, w};
  wire signed [25:0] wt  = ws * t;
  wire signed [18:0] wsb = {1'b0, wb};
  wire signed [35:0] wtt = wtb * tb;
  wire signed [49:0] wy  = wsb * yb;
  wire signed [53:0] wty = wtb * yb;

  function signed [48:0] residual;
    input signed [23:0] yv;
    input signed [47:0] av;
    input signed [55:0] mv;
    reg signed [56:0] e;
    begin
      e        = ({{25{yv[23]}}, yv, 8'd0} - {{9{av[47]}}, av}) - {mv[55], mv};
      residual = e[56:8];
    end
  endfunction

  function signed [15:0] cents_of;
    input signed [95:0] p;
    reg signed [95:0] v;
    begin
      v = p >>> 24;
      cents_of = v > CMAX ? CMAX : (v < -CMAX ? -CMAX : v[15:0]);
    end
  endfunction

  wire [5:0] emin2 = ex[0] < ex[1] ? ex[0] : ex[1];
  wire [7:0] sh0   = {1'b0, ex[0] - emin2, 1'b0};
  wire [7:0] sh1   = {1'b0, ex[1] - emin2, 1'b0};
  wire [5:0] sa    = cfg_addr - 6'd12;
  wire [5:0] ha    = cfg_addr - 6'd32;
  wire [95:0] wn0  = wa0 >> lsh;
  wire [95:0] wn1  = wa1 >> lsh;

  always @(posedge clk) begin
    if (cfg_we && cfg_addr >= 6'd12 && cfg_addr < 6'd24) scale[sa[3:0]] <= cfg_data[23:0];
    if (cfg_we && cfg_addr >= 6'd32 && cfg_addr < 6'd44) hweight[ha[3:0]] <= cfg_data[3:0];
  end

  task issue_mul;
    input signed [39:0] a;
    input signed [55:0] b;
    begin
      mul_a     <= a;
      mul_b     <= b;
      mul_start <= 1'b1;
      wait_op   <= 1'b1;
    end
  endtask

  task issue_div;
    input signed [95:0] n;
    input signed [67:0] d;
    begin
      div_n     <= n;
      div_d     <= d;
      div_start <= 1'b1;
      wait_op   <= 1'b1;
    end
  endtask

  always @(posedge clk) begin
    if (rst) begin
      state     <= IDLE;
      done      <= 1'b0;
      res_valid <= 1'b0;
      mul_start <= 1'b0;
      div_start <= 1'b0;
      p_valid   <= 1'b0;
      a_valid   <= 1'b0;
      b_valid   <= 1'b0;
      c_valid   <= 1'b0;
      d_valid   <= 1'b0;
      e_valid   <= 1'b0;
      f_valid   <= 1'b0;
      g_valid   <= 1'b0;
      wait_op   <= 1'b0;
      s         <= 3'd0;
      h         <= 1'b0;
      k         <= 7'd0;
      op        <= 4'd0;
    end else begin
      done      <= 1'b0;
      res_valid <= 1'b0;
      mul_start <= 1'b0;
      div_start <= 1'b0;
      case (state)
        IDLE: if (start) begin
          s     <= 3'd0;
          h     <= 1'b0;
          k     <= 7'd0;
          emin  <= 6'd63;
          state <= EMIN;
        end
        EMIN: begin
          if (k >= 1 && k <= WINDOW) begin
            if (e_k < emin) emin <= e_k;
            if (k == 1) p0 <= hist_data[38:15];
          end
          k <= k + 1'b1;
          if (k == WINDOW) begin
            k       <= 7'd0;
            p_valid <= 1'b0;
            s0      <= 26'd0;
            s1      <= 32'sd0;
            s2      <= 36'd0;
            sy      <= 50'sd0;
            sty     <= 54'sd0;
            a_valid <= 1'b0;
            b_valid <= 1'b0;
            state   <= ACC;
          end
        end
        ACC: begin
          p_valid <= k >= 1 && k <= WINDOW;
          if (k >= 1 && k <= WINDOW) begin
            pr <= r;
            pt <= 2 * (k - 1) - (WINDOW - 1);
            py <= dy;
          end
          a_valid <= p_valid;
          if (p_valid) begin
            w <= pr * pr;
            t <= pt;
            y <= py;
          end
          b_valid <= a_valid;
          if (a_valid) begin
            wb  <= w;
            tb  <= t;
            yb  <= y;
            wtb <= wt;
          end
          if (b_valid) begin
            s0  <= s0 + {8'd0, wb};
            s1  <= s1 + {{6{wtb[25]}}, wtb};
            s2  <= s2 + wtt;
            sy  <= sy + wy;
            sty <= sty + wty;
          end
          k <= k + 1'b1;
          if (k == WINDOW + 3) begin
            op      <= 4'd0;
            wait_op <= 1'b0;
            state   <= OPS;
          end
        end
        OPS: begin
          if (!wait_op) begin
            case (op)
              4'd0: issue_mul($signed({14'd0, s0}), {{2{sty[53]}}, sty});
              4'd1: issue_mul({{8{s1[31]}}, s1}, {{6{sy[49]}}, sy});
              4'd2: issue_mul($signed({14'd0, s0}), $signed({20'd0, s2}));
              4'd3: issue_mul({{8{s1[31]}}, s1}, {{24{s1[31]}}, s1});
              4'd4: issue_div(numr <<< 8, denr[67:0]);
              4'd5: issue_mul($signed({4'd0, s2}), {{6{sy[49]}}, sy});
              4'd6: issue_mul({{8{s1[31]}}, s1}, {{2{sty[53]}}, sty});
              4'd7: issue_div(anum <<< 8, denr[67:0]);
              4'd8: issue_mul($signed({36'd0, hweight[ch]}), denr[55:0]);
              4'd9: issue_div(prod <<< 20, $signed({12'd0, chi}) + 68'sd1);
              default: issue_mul($signed({16'd0, scale[ch]}), {{8{q[47]}}, q});
            endcase
          end else if (mul_done || div_done) begin
            wait_op <= 1'b0;
            op      <= op + 1'b1;
            case (op)
              4'd0: prod <= mul_p;
              4'd1: numr <= prod - mul_p;
              4'd2: prod <= mul_p;
              4'd3: denr <= prod - mul_p;
              4'd4: q <= div_q[47:0];
              4'd5: prod <= mul_p;
              4'd6: anum <= prod - mul_p;
              4'd7: begin
                icpt    <= div_q[47:0];
                k       <= 7'd0;
                chi     <= 56'd0;
                p_valid <= 1'b0;
                a_valid <= 1'b0;
                b_valid <= 1'b0;
                c_valid <= 1'b0;
                d_valid <= 1'b0;
                e_valid <= 1'b0;
                f_valid <= 1'b0;
                g_valid <= 1'b0;
                state   <= RES;
              end
              4'd8: prod <= mul_p;
              4'd9: wfull[h] <= div_q;
              default: begin
                cents[h] <= cents_of(mul_p);
                ex[h]    <= emin;
                state    <= NEXT;
              end
            endcase
          end
        end
        RES: begin
          p_valid <= k >= 1 && k <= WINDOW;
          if (k >= 1 && k <= WINDOW) begin
            pr <= r;
            pt <= 2 * (k - 1) - (WINDOW - 1);
            py <= dy;
          end
          a_valid <= p_valid;
          if (p_valid) begin
            w <= pr * pr;
            t <= pt;
            y <= py;
          end
          b_valid <= a_valid;
          if (a_valid) begin
            wb <= w;
            tb <= t;
            yb <= y;
          end
          c_valid <= b_valid;
          if (b_valid) begin
            wc <= wb;
            yc <= yb;
            mq <= q * tb;
          end
          d_valid <= c_valid;
          if (c_valid) begin
            wd <= wc;
            ed <= residual(yc, icpt, mq);
          end
          e_valid <= d_valid;
          if (d_valid) begin
            we <= wd;
            ce <= ed > RMAX ? 16'sd32767 : (ed < -RMAX ? -16'sd32767 : ed[15:0]);
          end
          f_valid <= e_valid;
          if (e_valid) begin
            wf <= we;
            rr <= ce * ce;
          end
          g_valid <= f_valid;
          if (f_valid) wr <= wf * rr;
          if (g_valid) chi <= chi + {8'd0, wr};
          k <= k + 1'b1;
          if (k == WINDOW + 8) begin
            wait_op <= 1'b0;
            state   <= OPS;
          end
        end
        NEXT: begin
          k    <= 7'd0;
          emin <= 6'd63;
          if (!h) begin
            h     <= 1'b1;
            state <= EMIN;
          end else begin
            state <= COMB;
          end
        end
        COMB: begin
          wa0   <= wfull[0] >> sh0;
          wa1   <= wfull[1] >> sh1;
          emix  <= emin2;
          state <= WIDE;
        end
        WIDE: begin
          wmax  <= wa0 > wa1 ? wa0 : wa1;
          state <= LENGTH;
        end
        LENGTH: begin
          blen  <= bit_length(wmax);
          state <= ALIGN;
        end
        ALIGN: begin
          lsh   <= blen > WBITS ? blen - WBITS : 7'd0;
          state <= SCALE;
        end
        SCALE: begin
          w0      <= wn0[27:0];
          w1      <= wn1[27:0];
          op      <= 4'd0;
          wait_op <= 1'b0;
          state   <= COPS;
        end
        COPS: begin
          if (!wait_op) begin
            case (op)
              4'd0: issue_mul($signed({12'd0, w0}), {{40{cents[0][15]}}, cents[0]});
              4'd1: issue_mul($signed({12'd0, w1}), {{40{cents[1][15]}}, cents[1]});
              default: issue_div(numr, $signed({40'd0, w0}) + $signed({40'd0, w1}));
            endcase
          end else if (mul_done || div_done) begin
            wait_op <= 1'b0;
            op      <= op + 1'b1;
            case (op)
              4'd0: prod <= mul_p;
              4'd1: numr <= prod + mul_p;
              default: begin
                res_valid  <= 1'b1;
                res_string <= s;
                res_cents  <= div_q[15:0];
                res_level  <= emix;
                state      <= EMIT;
              end
            endcase
          end
        end
        EMIT: begin
          if (s == 3'd5) begin
            done  <= 1'b1;
            state <= IDLE;
          end else begin
            s     <= s + 1'b1;
            h     <= 1'b0;
            k     <= 7'd0;
            emin  <= 6'd63;
            state <= EMIN;
          end
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule

`default_nettype wire