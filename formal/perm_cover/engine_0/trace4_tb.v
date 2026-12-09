`ifndef VERILATOR
module testbench;
  reg [4095:0] vcdfile;
  reg clock;
`else
module testbench(input clock, output reg genclock);
  initial genclock = 1;
`endif
  reg genclock = 1;
  reg [31:0] cycle = 0;
  reg [0:0] PI_mxr;
  reg [0:0] PI_eff_s;
  reg [1:0] PI_acc;
  reg [7:0] PI_f;
  reg [0:0] PI_sum;
  perm_formal UUT (
    .mxr(PI_mxr),
    .eff_s(PI_eff_s),
    .acc(PI_acc),
    .f(PI_f),
    .sum(PI_sum)
  );
`ifndef VERILATOR
  initial begin
    if ($value$plusargs("vcd=%s", vcdfile)) begin
      $dumpfile(vcdfile);
      $dumpvars(0, testbench);
    end
    #5 clock = 0;
    while (genclock) begin
      #5 clock = 0;
      #5 clock = 1;
    end
  end
`endif
  initial begin
`ifndef VERILATOR
    #1;
`endif

    // state 0
    PI_mxr = 1'b1;
    PI_eff_s = 1'b1;
    PI_acc = 2'b01;
    PI_f = 8'b10000110;
    PI_sum = 1'b0;
  end
  always @(posedge clock) begin
    genclock <= cycle < 0;
    cycle <= cycle + 1;
  end
endmodule
