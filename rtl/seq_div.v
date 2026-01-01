`default_nettype none

module seq_div #(
  parameter WN = 96,
  parameter WD = 68
) (
  input  wire                 clk,
  input  wire                 rst,
  input  wire                 start,
  input  wire signed [WN-1:0] n,
  input  wire signed [WD-1:0] d,
  output reg                  done,
  output reg  signed [WN-1:0] q
);
  localparam WC = $clog2(WN + 1);

  reg [WN-1:0] dividend;
  reg [WN-1:0] quo;
  reg [WD:0]   rem;
  reg [WD-1:0] dsr;
  reg          neg;
  reg          zero;
  reg [WC-1:0] left;
  reg          busy;
  reg          finish;

  wire [WD:0] shifted = {rem[WD-1:0], dividend[WN-1]};
  wire        fits    = shifted >= {1'b0, dsr};


  always @(posedge clk) begin
    if (rst) begin
      busy   <= 1'b0;
      finish <= 1'b0;
      done   <= 1'b0;
      quo    <= 0;
      neg    <= 1'b0;
      zero   <= 1'b1;
      q      <= 0;
    end else begin
      done   <= 1'b0;
      finish <= 1'b0;
      if (finish) begin
        q    <= zero ? {WN{1'b0}} : (neg ? -$signed(quo) : $signed(quo));
        done <= 1'b1;
      end
      if (start) begin
        dividend <= n[WN-1] ? -n : n;
        dsr      <= d[WD-1] ? -d : d;
        neg      <= n[WN-1] ^ d[WD-1];
        zero     <= d == 0;
        rem      <= 0;
        quo      <= 0;
        left     <= WN[WC-1:0];
        busy     <= 1'b1;
      end else if (busy) begin
        rem      <= fits ? shifted - {1'b0, dsr} : shifted;
        quo      <= {quo[WN-2:0], fits};
        dividend <= dividend << 1;
        left     <= left - 1'b1;
        if (left == 1) begin
          busy   <= 1'b0;
          finish <= 1'b1;
        end
      end
    end
  end
endmodule

`default_nettype wire