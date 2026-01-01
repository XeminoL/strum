`default_nettype none

module strum_core (
  input  wire        clk,
  input  wire        rst,
  input  wire        cfg_we,
  input  wire [5:0]  cfg_addr,
  input  wire [31:0] cfg_data,
  input  wire        smp_toggle,
  input  wire [15:0] smp_data,
  output wire        idle,
  output wire        overflow,
  output reg         out_valid,
  output reg         out_kind,
  output reg  [2:0]  out_string,
  output reg  [15:0] out_value,
  output reg  [5:0]  out_level
);
  localparam WAIT = 2'd0, CHAN = 2'd1, SOLVE = 2'd2;

  wire        in_valid;
  wire [15:0] in_data;
  wire [15:0] fifo_out;
  wire        fifo_empty, fifo_full;

  reg  [1:0]  state;
  reg         chan_start, solve_start;
  wire        chan_done, chan_solve;
  wire        solve_done;
  wire [5:0]  head;
  wire [8:0]  hist_addr;
  wire [38:0] hist_data;

  wire        ph_valid;
  wire [2:0]  ph_string;
  wire [15:0] ph_angle;
  wire        res_valid;
  wire [2:0]  res_string;
  wire [15:0] res_cents;
  wire [5:0]  res_level;

  assign idle = state == WAIT && fifo_empty && !in_valid;

  sample_sync sync (
    .clk(clk), .rst(rst), .smp_toggle(smp_toggle), .smp_data(smp_data),
    .valid(in_valid), .data(in_data)
  );

  sample_fifo #(.WIDTH(16), .DEPTH_LOG(3)) fifo (
    .clk(clk), .rst(rst), .push(in_valid), .din(in_data),
    .pop(chan_start), .dout(fifo_out), .empty(fifo_empty), .full(fifo_full), .overflow(overflow)
  );

  channelizer chan (
    .clk(clk), .rst(rst), .cfg_we(cfg_we), .cfg_addr(cfg_addr), .cfg_data(cfg_data),
    .start(chan_start), .x(fifo_out), .done(chan_done), .want_solve(chan_solve), .head(head),
    .hist_addr(hist_addr), .hist_data(hist_data),
    .ph_valid(ph_valid), .ph_string(ph_string), .ph_angle(ph_angle)
  );

  solver solver_unit (
    .clk(clk), .rst(rst), .cfg_we(cfg_we), .cfg_addr(cfg_addr), .cfg_data(cfg_data),
    .start(solve_start), .head(head), .hist_addr(hist_addr), .hist_data(hist_data),
    .done(solve_done), .res_valid(res_valid), .res_string(res_string),
    .res_cents(res_cents), .res_level(res_level)
  );

  always @(posedge clk) begin
    if (rst) begin
      state       <= WAIT;
      chan_start  <= 1'b0;
      solve_start <= 1'b0;
      out_valid   <= 1'b0;
    end else begin
      chan_start  <= 1'b0;
      solve_start <= 1'b0;
      case (state)
        WAIT: if (!fifo_empty && !chan_start) begin
          chan_start <= 1'b1;
          state      <= CHAN;
        end
        CHAN: if (chan_done) begin
          if (chan_solve) begin
            solve_start <= 1'b1;
            state       <= SOLVE;
          end else begin
            state <= WAIT;
          end
        end
        SOLVE: if (solve_done) state <= WAIT;
        default: state <= WAIT;
      endcase
      out_valid <= ph_valid || res_valid;
      if (ph_valid) begin
        out_kind   <= 1'b0;
        out_string <= ph_string;
        out_value  <= ph_angle;
        out_level  <= 6'd0;
      end else if (res_valid) begin
        out_kind   <= 1'b1;
        out_string <= res_string;
        out_value  <= res_cents;
        out_level  <= res_level;
      end
    end
  end
endmodule

`default_nettype wire