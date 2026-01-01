`timescale 1ns/1ps

module tb_fifo_sync;
  localparam N = 5000;

  reg clk = 0, rst = 1;
  reg aclk = 0;
  reg toggle = 0;
  reg [15:0] data = 0;
  reg pop = 0;
  wire valid, empty, full, overflow;
  wire [15:0] sdata, dout;
  reg [15:0] sent [0:N-1];
  integer i, got = 0, bad = 0, seed = 1027;

  sample_sync sync (.clk(clk), .rst(rst), .smp_toggle(toggle), .smp_data(data), .valid(valid), .data(sdata));
  sample_fifo #(.WIDTH(16), .DEPTH_LOG(3)) fifo (
    .clk(clk), .rst(rst), .push(valid), .din(sdata), .pop(pop), .dout(dout),
    .empty(empty), .full(full), .overflow(overflow)
  );

  always #5 clk = ~clk;
  always #37 aclk = ~aclk;

  always @(negedge clk) begin
    pop = !empty && ($random(seed) & 3) != 0;
    if (pop) begin
      if (dout !== sent[got]) begin
        bad = bad + 1;
        if (bad < 5) $display("FAIL sample %0d got %h want %h", got, dout, sent[got]);
      end
      got = got + 1;
    end
  end

  initial begin
    repeat (3) @(negedge clk);
    rst = 0;
    for (i = 0; i < N; i = i + 1) begin
      repeat (1 + ($random(seed) & 1)) @(posedge aclk);
      sent[i] = $random(seed);
      data = sent[i];
      toggle = ~toggle;
    end
    repeat (200) @(negedge clk);
    $display("sync+fifo %0d samples, %0d received, %0d bad, overflow %0d", N, got, bad, overflow);
    $finish;
  end
endmodule