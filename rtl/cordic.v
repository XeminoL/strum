`default_nettype none

module cordic (
  input  wire               clk,
  input  wire               rst,
  input  wire               start,
  input  wire signed [19:0] xin,
  input  wire signed [19:0] yin,
  output reg                done,
  output reg         [15:0] angle,
  output wire        [20:0] mag
);
  `include "tables.vh"

  reg signed [23:0] x, y;
  reg        [3:0]  step;
  reg               busy;

  wire signed [23:0] xs = x >>> step;
  wire signed [23:0] ys = y >>> step;

  assign mag = x[20:0];

  always @(posedge clk) begin
    if (rst) begin
      busy  <= 1'b0;
      done  <= 1'b0;
      angle <= 16'd0;
      x     <= 24'sd0;
      y     <= 24'sd0;
    end else begin
      done <= 1'b0;
      if (start) begin
        if (xin < 0) begin
          x     <= -{{4{xin[19]}}, xin};
          y     <= -{{4{yin[19]}}, yin};
          angle <= 16'd32768;
        end else begin
          x     <= {{4{xin[19]}}, xin};
          y     <= {{4{yin[19]}}, yin};
          angle <= 16'd0;
        end
        step <= 4'd0;
        busy <= 1'b1;
      end else if (busy) begin
        if (y < 0) begin
          x     <= x - ys;
          y     <= y + xs;
          angle <= angle - atan_step(step);
        end else begin
          x     <= x + ys;
          y     <= y - xs;
          angle <= angle + atan_step(step);
        end
        step <= step + 1'b1;
        if (step == 4'd15) begin
          busy <= 1'b0;
          done <= 1'b1;
        end
      end
    end
  end
endmodule

`default_nettype wire