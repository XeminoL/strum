`default_nettype none

module seq_mul #(
  parameter WA = 32,
  parameter WB = 56
) (
  input  wire                 clk,
  input  wire                 rst,
  input  wire                 start,
  input  wire signed [WA-1:0] a,
  input  wire signed [WB-1:0] b,
  output reg                  done,
  output reg  signed [WA+WB-1:0] p
);
  localparam WC = $clog2(WA + 1);

  reg [WA-1:0]    ma;
  reg [WA+WB-1:0] mb;
  reg [WA+WB-1:0] acc;
  reg             neg;
  reg [WC-1:0]    left;
  reg             busy;
  reg             finish;

  always @(posedge clk) begin
    if (rst) begin
      busy   <= 1'b0;
      finish <= 1'b0;
      done   <= 1'b0;
      acc    <= 0;
      neg    <= 1'b0;
      p      <= 0;
    end else begin
      done   <= 1'b0;
      finish <= 1'b0;
      if (finish) begin
        p    <= neg ? -$signed(acc) : $signed(acc);
        done <= 1'b1;
      end
      if (start) begin
        ma   <= a[WA-1] ? -a : a;
        mb   <= {{WA{1'b0}}, (b[WB-1] ? -b : b)};
        neg  <= a[WA-1] ^ b[WB-1];
        acc  <= 0;
        left <= WA[WC-1:0];
        busy <= 1'b1;
      end else if (busy) begin
        if (ma[0]) acc <= acc + mb;
        ma   <= ma >> 1;
        mb   <= mb << 1;
        left <= left - 1'b1;
        if (left == 1) begin
          busy   <= 1'b0;
          finish <= 1'b1;
        end
      end
    end
  end
endmodule

`default_nettype wire