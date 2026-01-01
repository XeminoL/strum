`default_nettype none

module sample_fifo #(
  parameter WIDTH = 16,
  parameter DEPTH_LOG = 3
) (
  input  wire             clk,
  input  wire             rst,
  input  wire             push,
  input  wire [WIDTH-1:0] din,
  input  wire             pop,
  output wire [WIDTH-1:0] dout,
  output wire             empty,
  output wire             full,
  output reg              overflow
);
  localparam DEPTH = 1 << DEPTH_LOG;

  reg [WIDTH-1:0]   mem [0:DEPTH-1];
  reg [DEPTH_LOG:0] wr, rd;

  assign empty = wr == rd;
  assign full  = (wr[DEPTH_LOG] != rd[DEPTH_LOG]) && (wr[DEPTH_LOG-1:0] == rd[DEPTH_LOG-1:0]);
  assign dout  = mem[rd[DEPTH_LOG-1:0]];

  always @(posedge clk) begin
    if (rst) begin
      wr       <= 0;
      rd       <= 0;
      overflow <= 1'b0;
    end else begin
      if (push && !full) begin
        mem[wr[DEPTH_LOG-1:0]] <= din;
        wr <= wr + 1'b1;
      end
      if (push && full) overflow <= 1'b1;
      if (pop && !empty) rd <= rd + 1'b1;
    end
  end
endmodule

`default_nettype wire