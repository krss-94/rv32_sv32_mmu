// Exhaustive self-checking TB: all {8 flag bits} x {3 acc} x {eff_s} x {sum} x {mxr} = 6144 combos.
module tb_perm;
  logic [7:0] f; logic [1:0] acc; logic eff_s, sum, mxr; logic ok, adf;
  sv32_perm dut(.pte_flags(f), .acc(acc), .eff_s(eff_s), .sum(sum), .mxr(mxr), .ok(ok), .ad_only_fail(adf));
  logic [3:0] exp_mem [0:8191];
  int n, bad;
  initial begin
    $readmemh("perm_expected.mem", exp_mem);
    n = 0; bad = 0;
    for (int idx = 0; idx < 8192; idx++) begin
      f = idx[7:0]; acc = idx[9:8]; eff_s = idx[10]; sum = idx[11]; mxr = idx[12];
      #1;
      if (acc != 2'd3) begin
        n++;
        if ({adf, ok} !== exp_mem[idx][1:0]) begin
          bad++;
          if (bad < 10) $display("MISMATCH idx=%0d f=%b acc=%0d s=%b sum=%b mxr=%b got ok=%b adf=%b exp=%b",
                                 idx, f, acc, eff_s, sum, mxr, ok, adf, exp_mem[idx][1:0]);
        end
      end
    end
    $display("PERM_EXHAUSTIVE combos=%0d mismatches=%0d %s", n, bad, (bad == 0 && n == 6144) ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
