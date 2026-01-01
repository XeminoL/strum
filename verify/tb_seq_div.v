`timescale 1ns/1ps

module tb_seq_div;
  localparam WN = 96, WD = 68, N = 20008;

  reg clk = 0, rst = 1, start = 0;
  reg  signed [WN-1:0] n;
  reg  signed [WD-1:0] d;
  wire done;
  wire signed [WN-1:0] q;
  reg  [263:0] vec [0:N-1];
  integer i, bad = 0;

  seq_div #(.WN(WN), .WD(WD)) dut (.clk(clk), .rst(rst), .start(start), .n(n), .d(d), .done(done), .q(q));

  always #5 clk = ~clk;

  initial begin
    $readmemh("div_vectors.hex", vec);
    repeat (3) @(negedge clk);
    rst = 0;
    for (i = 0; i < N; i = i + 1) begin
      n = vec[i][263:168];
      d = vec[i][163:96];
      @(negedge clk) start = 1;
      @(negedge clk) start = 0;
      while (!done) @(negedge clk);
      if (q !== vec[i][95:0]) begin
        bad = bad + 1;
        if (bad < 5) $display("FAIL %0d / %0d = %0d want %0d", n, d, q, $signed(vec[i][95:0]));
      end
    end
    $display("seq_div %0d vectors, %0d bad", N, bad);
    $finish;
  end
endmodule