`default_nettype none

module sample_sync (
  input  wire        clk,
  input  wire        rst,
  input  wire        smp_toggle,
  input  wire [15:0] smp_data,
  output reg         valid,
  output reg  [15:0] data
);
  reg [2:0] taps;

  always @(posedge clk) begin
    if (rst) begin
      taps  <= 3'b000;
      valid <= 1'b0;
      data  <= 16'd0;
    end else begin
      taps  <= {taps[1:0], smp_toggle};
      valid <= taps[2] ^ taps[1];
      if (taps[2] ^ taps[1]) data <= smp_data;
    end
  end
endmodule

`default_nettype wire