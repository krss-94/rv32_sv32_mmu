// Directed self-checking TB for sv32_tlb (ENTRIES=4).
// Directed gap-closers for the B12 TLB survivors (mutants on $procmux$760 flags hold-mux, $procmux$1001 same_idx mux).
// Standalone: does not modify tb_tlb.sv. Contract note: the MMU only fills V=1; this bench deliberately fills V=0.
module tb_tlb_open;
  localparam int N = 4;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;
  logic [19:0] lk_vpn; logic [8:0] lk_asid;
  logic hit; logic [1:0] hit_idx; logic [21:0] hit_ppn; logic hit_super; logic [7:0] hit_flags;
  logic fill_v; logic [19:0] fill_vpn; logic [8:0] fill_asid; logic [21:0] fill_ppn; logic fill_super; logic [7:0] fill_flags;
  logic inv_v; logic [1:0] inv_idx;
  logic sf_v, sf_va_v, sf_asid_v; logic [19:0] sf_vpn; logic [8:0] sf_asid;
  sv32_tlb #(.ENTRIES(N)) dut(.*);
  int errors = 0, checks = 0;
  task automatic check(input string name, input logic cond);
    checks++;
    if (!cond) begin errors++; $display("FAIL: %s @%0t", name, $time); end
  endtask
  task automatic idle();
    fill_v = 0; inv_v = 0; sf_v = 0; sf_va_v = 0; sf_asid_v = 0; sf_vpn = 0; sf_asid = 0;
    fill_vpn = 0; fill_asid = 0; fill_ppn = 0; fill_super = 0; fill_flags = 0; inv_idx = 0;
  endtask
  task automatic fill(input logic [19:0] vpn, input logic [8:0] asid, input logic [21:0] ppn,
                      input logic sup, input logic [7:0] fl);
    idle(); fill_v = 1; fill_vpn = vpn; fill_asid = asid; fill_ppn = ppn; fill_super = sup; fill_flags = fl;
    @(posedge clk); #1; idle();
  endtask
  task automatic sfence(input logic va_v, input logic [19:0] vpn, input logic as_v, input logic [8:0] asid);
    idle(); sf_v = 1; sf_va_v = va_v; sf_vpn = vpn; sf_asid_v = as_v; sf_asid = asid;
    @(posedge clk); #1; idle();
  endtask
  task automatic look(input logic [19:0] vpn, input logic [8:0] asid);
    lk_vpn = vpn; lk_asid = asid; #1;
  endtask
  localparam logic [7:0] FL  = 8'b1100_0111;  // D A _ _ _ W R V (non-global)
  localparam logic [7:0] FLG = 8'b1110_0111;  // global

  localparam logic [7:0] FV0 = 8'b1100_0110;  // V=0 pattern (isolated-TLB stimulus only; the MMU never fills V=0)
  logic [7:0] PAT;                            // A/B run with 3 patterns: FV0, its complement with G cleared (G changes tag semantics), FV0|G; every flag bit is seen as 0 and as 1
  initial begin
    idle(); lk_vpn = 0; lk_asid = 0;
    repeat (2) @(posedge clk); #1; rst_n = 1; #1;
    for (int pp = 0; pp < 3; pp++) begin
      PAT = (pp == 0) ? FV0 : (pp == 1) ? (~FV0 & 8'hDF) : (FV0 | 8'h20);   // pp2 = global (bit5=1)
      sfence(0, 0, 0, 0);
    // A. V-bit flag fidelity per slot, no invalidate in flight: fill slots 0..3 with V=0 flags, read back each
    for (int k = 0; k < N; k++) fill(20'h100 + k, 9'd3, 22'h900 + k, 0, PAT);
    for (int k = 0; k < N; k++) begin
      look(20'h100 + k, 9'd3);
      check($sformatf("A%0d: slot%0d flags preserved", pp, k), hit && hit_idx == k[1:0] && hit_flags == PAT && hit_ppn == 22'h900 + k);
    end
    // B. invalidate-by-index of another slot must not disturb the flags of the others (hold path under inv_v)
    for (int j = 0; j < N; j++) begin
      for (int k = 0; k < N; k++) if (k != j) begin
        sfence(0, 0, 0, 0);
        for (int m = 0; m < N; m++) fill(20'h100 + m, 9'd3, 22'h900 + m, 0, PAT);
        idle(); inv_v = 1; inv_idx = j[1:0]; @(posedge clk); #1; idle();
        look(20'h100 + k, 9'd3);
        check($sformatf("B%0d: inv slot%0d keeps slot%0d flags", pp, j, k), hit && hit_flags == PAT);
        look(20'h100 + j, 9'd3);
        check($sformatf("B%0d: inv slot%0d gone", pp, j), !hit);
      end
    end
    end
    // C. same-tag refill lands in the SAME slot, for every slot (same_idx mux), and leaves no duplicate
    for (int k = 0; k < N; k++) begin
      sfence(0, 0, 0, 0);
      for (int m = 0; m < N; m++) fill(20'h200 + m, 9'd4, 22'h400 + m, 0, FL);
      fill(20'h200 + k, 9'd4, 22'h777, 0, FL);
      look(20'h200 + k, 9'd4);
      check($sformatf("C: refill slot%0d same idx", k), hit && hit_idx == k[1:0] && hit_ppn == 22'h777);
      for (int m = 0; m < N; m++) if (m != k) begin
        look(20'h200 + m, 9'd4); check($sformatf("C: refill slot%0d keeps slot%0d", k, m), hit && hit_idx == m[1:0] && hit_ppn == 22'h400 + m);
      end
      idle(); inv_v = 1; inv_idx = k[1:0]; @(posedge clk); #1; idle();
      look(20'h200 + k, 9'd4); check($sformatf("C: refill slot%0d no duplicate", k), !hit);
    end
    // D. same-tag refill into a FULL TLB must not advance the round-robin pointer / evict
    sfence(0, 0, 0, 0);
    for (int m = 0; m < N; m++) fill(20'h300 + m, 9'd6, 22'h500 + m, 0, FL);
    fill(20'h302, 9'd6, 22'h888, 0, FL);
    fill(20'h3FF, 9'd6, 22'h999, 0, FL);       // new tag, full: must evict slot 0 (rr_ptr still 0)
    look(20'h300, 9'd6); check("D: rr_ptr not advanced by same-tag refill (slot0 evicted by new tag)", !hit);
    look(20'h3FF, 9'd6); check("D: new tag in slot0", hit && hit_idx == 0);
    look(20'h301, 9'd6); check("D: slot1 intact", hit);
    // E. inv_v and fill_v in the SAME cycle (spec: invalidate-by-index has priority over fill): the fill must have NO effect at all,
    //    in particular a same-tag refill aimed at slot k must not touch slot k's flags/ppn (hold path under inv_v), for every k and every j != k.
    for (int k = 0; k < N; k++) for (int j = 0; j < N; j++) if (j != k) begin
      sfence(0, 0, 0, 0);
      for (int m = 0; m < N; m++) fill(20'h400 + m, 9'd5, 22'h600 + m, 0, FL);
      idle(); inv_v = 1; inv_idx = j[1:0];
      fill_v = 1; fill_vpn = 20'h400 + k; fill_asid = 9'd5; fill_ppn = 22'h3AA; fill_super = 0; fill_flags = FV0;
      @(posedge clk); #1; idle();
      look(20'h400 + j, 9'd5); check($sformatf("E: inv slot%0d wins over same-cycle fill (slot%0d tag)", j, k), !hit);
      look(20'h400 + k, 9'd5);
      check($sformatf("E: same-cycle inv slot%0d keeps slot%0d flags", j, k), hit && hit_idx == k[1:0] && hit_flags == FL);
      check($sformatf("E: same-cycle inv slot%0d keeps slot%0d ppn", j, k), hit && hit_ppn == 22'h600 + k);
    end
    // F. round-robin: in a FULL TLB, successive distinct-tag fills must go to successive slots (r, r+1, r+2, ... mod 4) -- kills a stuck rr_ptr (B10b m15)
    begin
      int r;
      sfence(0, 0, 0, 0);
      for (int m = 0; m < N; m++) fill(20'h500 + m, 9'd7, 22'h700 + m, 0, FL);
      fill(20'h5F0, 9'd7, 22'h7F0, 0, FL);
      look(20'h5F0, 9'd7); check("F: first evict hits", hit); r = hit_idx;
      for (int i = 1; i <= 6; i++) begin
        fill(20'h5F0 + i, 9'd7, 22'h7F0 + i, 0, FL);
        look(20'h5F0 + i, 9'd7);
        check($sformatf("F: fill #%0d lands in slot (r+%0d)%%4", i + 1, i), hit && hit_idx == 2'((r + i) % N));
      end
    end
    $display("TLB_OPEN checks=%0d errors=%0d %s", checks, errors, errors == 0 ? "PASS" : "FAIL");
    $finish;
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
