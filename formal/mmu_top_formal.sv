// Formal wrapper for sv32_mmu_top (2-entry I and D TLBs). Properties are in the RTL under SV32_FORMAL_PROPS.
// This file only states the CALLER CONTRACT (assumptions) and the memory model:
//  C1 request fields (and satp) stay stable from req_valid until done;  C2 a fault-done request drops next cycle;
//  C5 (B9c) satp may change only in the cycle after a walk_kill pulse (the core kills walks on every satp write; sfence is separate).
//  C3 memory answers a read after >=1 and <=3 cycles, data is free;     C4 reset in the first cycle, idle then.
module mmu_top_formal (
  input logic clk, input logic rst_n,
  input logic [21:0] satp_ppn, input logic [8:0] satp_asid,
  input logic i_req_valid, input logic i_xlate_en, input logic [31:0] i_va, input logic i_eff_s,
  input logic d_req_valid, input logic d_xlate_en, input logic [31:0] d_va, input logic d_store, input logic d_eff_s,
  input logic d_sum, input logic d_mxr,
  input logic sf_v, input logic sf_va_v, input logic [31:0] sf_va, input logic sf_asid_v, input logic [8:0] sf_asid,
  input logic walk_kill,   // B9c: free input (a satp write); the only constraint is C5 below
  input logic mem_rvalid, input logic [31:0] mem_rdata);
  wire [31:0] dbg_stale_drop_cnt, dbg_stale_fill_cnt;
  wire i_done, i_fault, d_done, d_fault, mem_rd; wire [31:0] i_pa, d_pa, mem_addr; wire [3:0] i_cause, d_cause;
  sv32_mmu_top #(.I_ENTRIES(2), .D_ENTRIES(2),
`ifdef ARB_RR
    .ARB_MODE(1)
`else
    .ARB_MODE(0)
`endif
  ) dut (.*);

  reg init = 1; always @(posedge clk) init <= 0;
  always @* if (init) assume (!rst_n); else assume (rst_n);
  always @* if (init) assume (!i_req_valid && !d_req_valid && !sf_v);

  // C1: hold request + context until done
  reg p_kill; initial p_kill = 0; always @(posedge clk) p_kill <= walk_kill;
  reg p_ip, p_dp, p_ixl, p_dxl, p_ieff, p_deff, p_dst, p_dsum, p_dmxr, p_ifdone, p_dfdone;
  reg [31:0] p_iva, p_dva; reg [21:0] p_sppn; reg [8:0] p_sasid;
  initial begin p_ip = 0; p_dp = 0; p_ifdone = 0; p_dfdone = 0; end
  always @(posedge clk) begin
    p_ip <= i_req_valid && !i_done; p_dp <= d_req_valid && !d_done;
    p_ixl <= i_xlate_en; p_dxl <= d_xlate_en; p_ieff <= i_eff_s; p_deff <= d_eff_s; p_dst <= d_store; p_dsum <= d_sum; p_dmxr <= d_mxr;
    p_iva <= i_va; p_dva <= d_va; p_sppn <= satp_ppn; p_sasid <= satp_asid;
    p_ifdone <= i_req_valid && i_done && i_fault; p_dfdone <= d_req_valid && d_done && d_fault;   // C2
  end
  always @* if (!init) begin
    if (p_ip) assume (i_req_valid && i_xlate_en == p_ixl && i_va == p_iva && i_eff_s == p_ieff);
    if (p_dp) assume (d_req_valid && d_xlate_en == p_dxl && d_va == p_dva && d_eff_s == p_deff && d_store == p_dst && d_sum == p_dsum && d_mxr == p_dmxr);
    if ((p_ip || p_dp) && !p_kill) assume (satp_ppn == p_sppn && satp_asid == p_sasid);   // C1 for satp, relaxed by C5
    if (p_ifdone) assume (!i_req_valid);
    if (p_dfdone) assume (!d_req_valid);
  end
  // C3: memory model (same as ptw_formal)
  reg pend_q; reg [1:0] lc;
  initial begin pend_q = 0; lc = 0; end
  always @(posedge clk) begin
    pend_q <= mem_rd | (pend_q & ~mem_rvalid);
    lc <= !pend_q ? 2'd0 : (lc == 2'd3 ? lc : lc + 2'd1);
  end
  always @* if (!pend_q) assume (!mem_rvalid);
  always @* if (pend_q && lc >= 2'd2) assume (mem_rvalid);
`ifdef SV32_FORMAL_SVA_PROVE
  // Helper invariants for unbounded SVA k-induction (proved from reset; zero new assumptions)
  wire [2:0] f_ptw_st = dut.u_ptw.state;
  always @* if (!init) begin
    a_h_ptw_valid_st: assert (f_ptw_st <= 3'd5);
    a_h_ptw_pend:     assert (pend_q == (f_ptw_st == 3'd2 || f_ptw_st == 3'd4));
    a_h_ptw_lc:       assert (!pend_q || lc <= 2'd2);
    a_h_ptw_nonneg:   assert (dut.u_sva.rd_cnt >= 0 && dut.u_sva.walk_age >= 0);
    a_h_ptw_rd_cnt:   assert (dut.u_sva.rd_cnt <= (
      (f_ptw_st == 3'd1) ? 0 :
      (f_ptw_st == 3'd2 || f_ptw_st == 3'd3) ? 1 : 2));
    a_h_ptw_age:      assert (dut.u_sva.walk_age <= (
      (f_ptw_st == 3'd0 || f_ptw_st == 3'd1) ? 0 :
      (f_ptw_st == 3'd2) ? (1 + {30'd0, lc}) :
      (f_ptw_st == 3'd3) ? 4 :
      (f_ptw_st == 3'd4) ? (5 + {30'd0, lc}) : 8));
  end
`endif
endmodule
// SPDX-License-Identifier: Apache-2.0
