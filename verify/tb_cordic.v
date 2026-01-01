`timescale 1ns/1ps

module tb_cordic;
  localparam N = 50012;

  reg clk = 0, rst = 1, start = 0;
  reg  signed [19:0] x, y;
  wire done;
  wire [15:0] angle;
  wire [20:0] mag;
  reg  [79:0] vec [0:N-1];
  integer i, bad = 0;

  cordic dut (.clk(clk), .rst(rst), .start(start), .xin(x), .yin(y), .done(done), .angle(angle), .mag(mag));

  always #5 clk = ~clk;

  initial begin
    $readmemh("cordic_vectors.hex", vec);
    repeat (3) @(negedge clk);
    rst = 0;
    for (i = 0; i < N; i = i + 1) begin
      x = vec[i][79:60];
      y = vec[i][59:40];
      @(negedge clk) start = 1;
      @(negedge clk) start = 0;
      while (!done) @(negedge clk);
      if (angle !== vec[i][39:24] || mag !== vec[i][20:0]) begin
        bad = bad + 1;
        if (bad < 5) $display("FAIL (%0d,%0d) angle %0d mag %0d want %0d %0d", x, y, angle, mag, vec[i][39:24], vec[i][20:0]);
      end
    end
    $display("cordic %0d vectors, %0d bad", N, bad);
    $finish;
  end
endmodule