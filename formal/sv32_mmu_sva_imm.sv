// Concurrent SVA for sv32_mmu_top, bound by sva/mmu_bind.sv. Run under Verilator (--assert) in the MMU TBs.
// These are SIMULATION checks: Yosys 0.33 cannot read them, so the formal proofs use the immediate-assert wrappers in formal/.
module sv32_mmu_sva (
  input logic clk, rst_n,
  input logic i_req_valid, i_xlate_en, i_done, i_fault, i_eff_s, input logic [3:0] i_cause, input logic [31:0] i_va, i_pa,
  input logic d_req_valid, d_xlate_en, d_done, d_fault, d_store, input logic [3:0] d_cause, input logic [31:0] d_va, d_pa,
  input logic sf_v,
  input logic mem_rd, input logic [31:0] mem_addr,
  input logic grant_valid,
  input logic ptw_req_valid, ptw_req_ready, ptw_resp_valid, arb_busy, owner_d
);
  // Simulator limits (v5.020): no default-disable-iff and no ranged cycle delay, so every property carries its own clock/disable.

  // handshake sanity
  always @(posedge clk) if (rst_n) a_i_done_needs_req: assert (!(i_done) || (i_req_valid));
  always @(posedge clk) if (rst_n) a_d_done_needs_req: assert (!(d_done) || (d_req_valid));
  always @(posedge clk) if (rst_n) a_i_fault_is_done: assert (!(i_fault) || (i_done));
  always @(posedge clk) if (rst_n) a_d_fault_is_done: assert (!(d_fault) || (d_done));
  // fault codes: fetch -> 12, load -> 13, store -> 15
  always @(posedge clk) if (rst_n) a_i_cause: assert (!(i_fault) || (i_cause == 4'd12));
  always @(posedge clk) if (rst_n) a_d_cause: assert (!(d_fault) || (d_cause == (d_store ? 4'd15 : 4'd13)));
  // bypass: translation off => immediate identity mapping, never a fault
  always @(posedge clk) if (rst_n) a_i_bypass: assert (!((i_req_valid && !i_xlate_en)) || ((i_done && !i_fault && i_pa == i_va)));
  always @(posedge clk) if (rst_n) a_d_bypass: assert (!((d_req_valid && !d_xlate_en)) || ((d_done && !d_fault && d_pa == d_va)));
  // a latched fault stays until the request drops (the request fields are stable by contract)
  reg a_i_fault_sticky_pa = 1'b0;
  always @(posedge clk) begin a_i_fault_sticky_pa <= rst_n && ((i_req_valid && i_fault && !sf_v)); if (rst_n && a_i_fault_sticky_pa) a_i_fault_sticky: assert ((!i_req_valid || i_fault)); end
  reg a_d_fault_sticky_pa = 1'b0;
  always @(posedge clk) begin a_d_fault_sticky_pa <= rst_n && ((d_req_valid && d_fault && !sf_v)); if (rst_n && a_d_fault_sticky_pa) a_d_fault_sticky: assert ((!d_req_valid || d_fault)); end
  // walker: one walk in flight, reads are word aligned, a grant only into a ready walker and never while busy
  always @(posedge clk) if (rst_n) a_mem_aligned: assert (!(mem_rd) || (mem_addr[1:0] == 2'b00));
  always @(posedge clk) if (rst_n) a_grant_ready: assert (!(grant_valid) || (ptw_req_ready));
  always @(posedge clk) if (rst_n) a_grant_not_busy: assert (!(grant_valid) || (!arb_busy));
  always @(posedge clk) if (rst_n) a_no_resp_idle: assert (!(ptw_resp_valid) || (arb_busy));
  // walker reads per walk <= 2: count reads between a grant and its response
  int rd_cnt;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) rd_cnt <= 0; else if (grant_valid) rd_cnt <= 0; else if (mem_rd) rd_cnt <= rd_cnt + 1;
  always @(posedge clk) if (rst_n) a_max_two_reads: assert (rd_cnt <= 2);
  // bounded progress: a busy walker answers within 30 cycles (formal bound is 18 with PTW memory latency <= 3)
  int walk_age;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) walk_age <= 0; else if (!arb_busy || ptw_resp_valid) walk_age <= 0; else walk_age <= walk_age + 1;
  always @(posedge clk) if (rst_n) a_walk_bounded: assert (walk_age <= 30);
  // covers (simulation)
  c_i_fault: cover property (@(posedge clk) disable iff (!rst_n) i_fault);
  c_d_fault: cover property (@(posedge clk) disable iff (!rst_n) d_fault);
  c_two_reads: cover property (@(posedge clk) disable iff (!rst_n) rd_cnt == 2);
  c_sf_during_walk: cover property (@(posedge clk) disable iff (!rst_n) sf_v && arb_busy);
endmodule
// SPDX-License-Identifier: Apache-2.0
