`timescale 1ns/1ps

module tb_seq_mul;
  localparam WA = 40, WB = 56, N = 20000;

  reg clk = 0, rst = 1, start = 0;
  reg  signed [WA-1:0] a;
  reg  signed [WB-1:0] b;
  wire done;
  wire signed [WA+WB-1:0] p;
  reg  signed [WA+WB-1:0] want;
  integer i, bad = 0, seed = 1025;

  seq_mul #(.WA(WA), .WB(WB)) dut (.clk(clk), .rst(rst), .start(start), .a(a), .b(b), .done(done), .p(p));

  always #5 clk = ~clk;

  task run;
    input signed [WA-1:0] ta;
    input signed [WB-1:0] tb;
    begin
      a = ta;
      b = tb;
      want = ta * tb;
      @(negedge clk) start = 1;
      @(negedge clk) start = 0;
      while (!done) @(negedge clk);
      if (p !== want) begin
        bad = bad + 1;
        if (bad < 5) $display("FAIL %0d * %0d = %0d want %0d", ta, tb, p, want);
      end
    end
  endtask

  initial begin
    repeat (3) @(negedge clk);
    rst = 0;
    run(0, 0);
    run(-1, -1);
    run({1'b1, {WA-1{1'b0}}}, {1'b1, {WB-1{1'b0}}});
    run({1'b0, {WA-1{1'b1}}}, {1'b0, {WB-1{1'b1}}});
    run({1'b1, {WA-1{1'b0}}}, 1);
    for (i = 0; i < N; i = i + 1)
      run({$random(seed), $random(seed)} >>> ($random(seed) & 39), {$random(seed), $random(seed)} >>> ($random(seed) & 63));
    $display("seq_mul %0d cases, %0d bad", N + 5, bad);
    $finish;
  end
endmodule