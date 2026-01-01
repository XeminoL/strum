`default_nettype none

module channelizer (
  input  wire               clk,
  input  wire               rst,
  input  wire               cfg_we,
  input  wire        [5:0]  cfg_addr,
  input  wire        [31:0] cfg_data,
  input  wire               start,
  input  wire signed [15:0] x,
  output reg                done,
  output reg                want_solve,
  output reg         [5:0]  head,
  input  wire        [8:0]  hist_addr,
  output reg         [38:0] hist_data,
  output reg                ph_valid,
  output reg         [2:0]  ph_string,
  output reg         [15:0] ph_angle
);
  `include "tables.vh"

  localparam CH = 12;
  localparam WINDOW = 40;
  localparam UPDATE = 5;

  localparam IDLE = 3'd0, FRONT = 3'd1, LOAD = 3'd2, NORM = 3'd3, SHIFT = 3'd4, ROT = 3'd5, WRITE = 3'd6;

  reg [31:0] inc [0:CH-1];
  reg [15:0] block;

  reg        [31:0] phase  [0:CH-1];
  reg signed [41:0] acc_i  [0:CH-1];
  reg signed [41:0] acc_q  [0:CH-1];
  reg signed [35:0] d1i_a  [0:CH-1];
  reg signed [35:0] d1i_b  [0:CH-1];
  reg signed [35:0] d1q_a  [0:CH-1];
  reg signed [35:0] d1q_b  [0:CH-1];
  reg signed [35:0] d2i_a  [0:CH-1];
  reg signed [35:0] d2i_b  [0:CH-1];
  reg signed [35:0] d2q_a  [0:CH-1];
  reg signed [35:0] d2q_b  [0:CH-1];
  reg        [15:0] last   [0:CH-1];
  reg        [23:0] unwrap [0:CH-1];
  reg        [38:0] hist   [0:CH*WINDOW-1];

  reg [2:0]  state;
  reg [3:0]  k;
  reg [3:0]  bc;
  reg [15:0] count;
  reg [5:0]  filled;
  reg [2:0]  since;

  reg               v0, v1, v2;
  reg        [3:0]  ch0, ch1, ch2;
  reg        [9:0]  pw0;
  reg signed [15:0] xs, x1, sn1, cs1;
  reg signed [31:0] pi2, pq2;

  reg signed [35:0] zi, zq;
  reg        [5:0]  lead;
  reg signed [19:0] xi, xq;
  reg               rot_start;

  wire        [15:0] rot_angle;
  wire        [20:0] rot_mag;
  wire               rot_done;

  function [5:0] sign_bits;
    input [35:0] v;
    integer b;
    reg stop;
    begin
      sign_bits = 6'd0;
      stop = 1'b0;
      for (b = 34; b >= 0; b = b - 1) begin
        if (!stop && v[b] == v[35]) sign_bits = sign_bits + 1'b1;
        else stop = 1'b1;
      end
    end
  endfunction

  function signed [15:0] sine10;
    input [9:0] p;
    reg [15:0] v;
    begin
      v = p[8] ? quarter_sine(8'd255 - p[7:0]) : quarter_sine(p[7:0]);
      sine10 = p[9] ? -$signed(v) : $signed(v);
    end
  endfunction

  wire signed [35:0] ni = zi <<< lead;
  wire signed [35:0] nq = zq <<< lead;

  wire signed [41:0] bwi = acc_i[bc] >>> 10;
  wire signed [41:0] bwq = acc_q[bc] >>> 10;
  wire signed [35:0] bi  = {{4{bwi[31]}}, bwi[31:0]};
  wire signed [35:0] bq  = {{4{bwq[31]}}, bwq[31:0]};
  wire signed [35:0] s1i = bi + d1i_a[bc] + d1i_b[bc];
  wire signed [35:0] s1q = bq + d1q_a[bc] + d1q_b[bc];

  wire [15:0] delta = rot_angle - last[bc];
  wire [8:0]  hist_slot = {5'd0, bc} * 9'd40 + {3'd0, head};

  cordic rot (
    .clk(clk), .rst(rst), .start(rot_start),
    .xin(xi), .yin(xq),
    .done(rot_done), .angle(rot_angle), .mag(rot_mag)
  );

  integer i;

  always @(posedge clk) begin
    if (cfg_we) begin
      if (cfg_addr < CH) inc[cfg_addr[3:0]] <= cfg_data;
      if (cfg_addr == 6'd24) block <= cfg_data[15:0];
    end
  end

  always @(posedge clk) hist_data <= hist[hist_addr];

  always @(posedge clk) begin
    if (rst) begin
      state     <= IDLE;
      done      <= 1'b0;
      want_solve <= 1'b0;
      ph_valid  <= 1'b0;
      rot_start <= 1'b0;
      head      <= 6'd0;
      count     <= 16'd0;
      filled    <= 6'd0;
      since     <= 3'd0;
      v0        <= 1'b0;
      v1        <= 1'b0;
      v2        <= 1'b0;
      for (i = 0; i < CH; i = i + 1) begin
        phase[i]  <= 32'd0;
        acc_i[i]  <= 42'sd0;
        acc_q[i]  <= 42'sd0;
        d1i_a[i]  <= 36'sd0;
        d1i_b[i]  <= 36'sd0;
        d1q_a[i]  <= 36'sd0;
        d1q_b[i]  <= 36'sd0;
        d2i_a[i]  <= 36'sd0;
        d2i_b[i]  <= 36'sd0;
        d2q_a[i]  <= 36'sd0;
        d2q_b[i]  <= 36'sd0;
        last[i]   <= 16'd0;
        unwrap[i] <= 24'd0;
      end
    end else begin
      done      <= 1'b0;
      want_solve <= 1'b0;
      ph_valid  <= 1'b0;
      rot_start <= 1'b0;
      case (state)
        IDLE: if (start) begin
          xs    <= x;
          k     <= 4'd0;
          v0    <= 1'b0;
          v1    <= 1'b0;
          v2    <= 1'b0;
          state <= FRONT;
        end
        FRONT: begin
          if (k < CH) begin
            pw0      <= phase[k][31:22];
            ch0      <= k;
            v0       <= 1'b1;
            phase[k] <= phase[k] + inc[k];
          end else begin
            v0 <= 1'b0;
          end
          v1  <= v0;
          ch1 <= ch0;
          x1  <= xs;
          sn1 <= sine10(pw0);
          cs1 <= sine10(pw0 + 10'd256);
          v2  <= v1;
          ch2 <= ch1;
          pi2 <= x1 * cs1;
          pq2 <= x1 * sn1;
          if (v2) begin
            acc_i[ch2] <= acc_i[ch2] + {{10{pi2[31]}}, pi2};
            acc_q[ch2] <= acc_q[ch2] - {{10{pq2[31]}}, pq2};
          end
          k <= k + 1'b1;
          if (k == CH + 2) begin
            if (count == block - 1'b1) begin
              count <= 16'd0;
              bc    <= 4'd0;
              state <= LOAD;
            end else begin
              count <= count + 1'b1;
              done  <= 1'b1;
              state <= IDLE;
            end
          end
        end
        LOAD: begin
          acc_i[bc] <= 42'sd0;
          acc_q[bc] <= 42'sd0;
          d1i_b[bc] <= d1i_a[bc];
          d1i_a[bc] <= bi;
          d1q_b[bc] <= d1q_a[bc];
          d1q_a[bc] <= bq;
          d2i_b[bc] <= d2i_a[bc];
          d2i_a[bc] <= s1i;
          d2q_b[bc] <= d2q_a[bc];
          d2q_a[bc] <= s1q;
          zi    <= s1i + d2i_a[bc] + d2i_b[bc];
          zq    <= s1q + d2q_a[bc] + d2q_b[bc];
          state <= NORM;
        end
        NORM: begin
          lead  <= sign_bits(zi) < sign_bits(zq) ? sign_bits(zi) : sign_bits(zq);
          state <= SHIFT;
        end
        SHIFT: begin
          xi        <= ni[35:16];
          xq        <= nq[35:16];
          rot_start <= 1'b1;
          state     <= ROT;
        end
        ROT: if (rot_done) state <= WRITE;
        WRITE: begin
          last[bc]   <= rot_angle;
          unwrap[bc] <= unwrap[bc] + {{8{delta[15]}}, delta};
          hist[hist_slot] <= {unwrap[bc] + {{8{delta[15]}}, delta}, rot_mag[20:12], lead};
          if (!bc[0]) begin
            ph_valid  <= 1'b1;
            ph_string <= bc[3:1];
            ph_angle  <= rot_angle;
          end
          if (bc == CH - 1) begin
            head   <= head == WINDOW - 1 ? 6'd0 : head + 1'b1;
            filled <= filled == WINDOW ? filled : filled + 1'b1;
            if (since == UPDATE - 1) begin
              since <= 3'd0;
              want_solve <= filled >= WINDOW - 1;
            end else begin
              since <= since + 1'b1;
            end
            done  <= 1'b1;
            state <= IDLE;
          end else begin
            bc    <= bc + 1'b1;
            state <= LOAD;
          end
        end
        default: state <= IDLE;
      endcase
    end
  end
endmodule

`default_nettype wire