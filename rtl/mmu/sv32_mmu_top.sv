// Sv32 MMU: split I/D TLBs + shared walker. Per-side request/done handshake.
//  - Hold *_req_valid and the request fields (and satp/priv context) stable until *_done.
//  - *_done is combinational: TLB hit with permission OK, a fault, or bypass (translation off).
//  - Faults are latched per side until its request drops.
//  - D4: an A/D-only permission failure on a hit invalidates that entry and re-walks.
//  - sfence while a walk is in flight discards that walk's result and re-walks.
//  - B9c: walk_kill (satp write) does the same without invalidating any TLB entry. A generation counter
//    (bumped by sfence and walk_kill, sampled at walker grant) independently checks every fill.
module sv32_mmu_top #(
  parameter int I_ENTRIES = 4,
  parameter int D_ENTRIES = 4,
  parameter int ARB_MODE  = 0
) (
  input  logic        clk,
  input  logic        rst_n,
  // context (shared)
  input  logic [21:0] satp_ppn,
  input  logic [8:0]  satp_asid,
  // instruction side
  input  logic        i_req_valid,
  input  logic        i_xlate_en,     // paging active for this fetch
  input  logic [31:0] i_va,
  input  logic        i_eff_s,
  output logic        i_done,
  output logic [31:0] i_pa,
  output logic        i_fault,
  output logic [3:0]  i_cause,
  // data side
  input  logic        d_req_valid,
  input  logic        d_xlate_en,
  input  logic [31:0] d_va,
  input  logic        d_store,
  input  logic        d_eff_s,
  input  logic        d_sum,
  input  logic        d_mxr,
  output logic        d_done,
  output logic [31:0] d_pa,
  output logic        d_fault,
  output logic [3:0]  d_cause,
  // sfence.vma (single-cycle strobe)
  input  logic        sf_v,
  input  logic        sf_va_v,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [31:0] sf_va,          // page offset bits unused
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic        sf_asid_v,
  input  logic [8:0]  sf_asid,
  // B9c: discard any walk in flight WITHOUT touching TLB entries (satp write: the walk's root/ASID may be stale)
  input  logic        walk_kill,
  // B9c debug (not architectural): walk results dropped as stale; fills whose walk generation != current (must stay 0)
  output logic [31:0] dbg_stale_drop_cnt,
  output logic [31:0] dbg_stale_fill_cnt,
  // walker memory port
  output logic        mem_rd,
  output logic [31:0] mem_addr,
  input  logic        mem_rvalid,
  input  logic [31:0] mem_rdata
);
  import sv32_pkg::*;

  // ---------- walker + arbiter ----------
  logic        ptw_req_valid, ptw_req_ready, ptw_resp_valid, ptw_resp_fault, ptw_resp_super;
  logic [3:0]  ptw_resp_cause;
  logic [21:0] ptw_resp_ppn;
  logic [7:0]  ptw_resp_flags;
  logic [19:0] ptw_resp_vpn;
  logic [1:0]  ptw_nreads;
  logic        grant_valid, grant_d, owner_d, arb_busy;
  logic        i_need_walk, d_need_walk;
  logic        i_issued, d_issued, i_stale, d_stale;

  sv32_ptw_arb #(.ARB_MODE(ARB_MODE)) u_arb (
    .clk, .rst_n, .req_i(i_need_walk), .req_d(d_need_walk), .ptw_ready(ptw_req_ready),
    .ptw_resp_valid, .grant_valid, .grant_d, .owner_d, .busy(arb_busy));

  assign ptw_req_valid = grant_valid;
  wire [31:0] w_va      = grant_d ? d_va : i_va;
  wire [1:0]  w_acc     = grant_d ? (d_store ? ACC_STORE : ACC_LOAD) : ACC_FETCH;
  wire        w_eff_s   = grant_d ? d_eff_s : i_eff_s;
  wire        w_sum     = grant_d ? d_sum   : 1'b0;
  wire        w_mxr     = grant_d ? d_mxr   : 1'b0;

  sv32_ptw u_ptw (
    .clk, .rst_n,
    .req_valid(ptw_req_valid), .req_ready(ptw_req_ready), .req_va(w_va), .req_acc(w_acc),
    .req_eff_s(w_eff_s), .req_sum(w_sum), .req_mxr(w_mxr), .req_satp_ppn(satp_ppn),
    .mem_rd, .mem_addr, .mem_rvalid, .mem_rdata,
    .resp_valid(ptw_resp_valid), .resp_fault(ptw_resp_fault), .resp_cause(ptw_resp_cause),
    .resp_ppn(ptw_resp_ppn), .resp_super(ptw_resp_super), .resp_flags(ptw_resp_flags),
    .resp_vpn(ptw_resp_vpn), .resp_nreads(ptw_nreads));

  /* verilator lint_off UNUSEDSIGNAL */
  wire _unused = &{1'b0, ptw_nreads, arb_busy};
  /* verilator lint_on UNUSEDSIGNAL */

  // ---------- per-side logic ----------
  // Instruction side
  logic        i_hit, i_hit_super, i_inv;
  logic [$clog2(I_ENTRIES)-1:0] i_hit_idx;
  logic [21:0] i_hit_ppn; logic [7:0] i_hit_flags;
  logic        i_pok, i_adf, i_flt_q; logic [3:0] i_flt_cause_q;
  // Data side
  logic        d_hit, d_hit_super, d_inv;
  logic [$clog2(D_ENTRIES)-1:0] d_hit_idx;
  logic [21:0] d_hit_ppn; logic [7:0] d_hit_flags;
  logic        d_pok, d_adf, d_flt_q; logic [3:0] d_flt_cause_q;
  wire  [1:0]  d_acc = d_store ? ACC_STORE : ACC_LOAD;

  sv32_perm u_iperm (.pte_flags(i_hit_flags), .acc(ACC_FETCH), .eff_s(i_eff_s), .sum(1'b0), .mxr(1'b0),
                     .ok(i_pok), .ad_only_fail(i_adf));
  sv32_perm u_dperm (.pte_flags(d_hit_flags), .acc(d_acc), .eff_s(d_eff_s), .sum(d_sum), .mxr(d_mxr),
                     .ok(d_pok), .ad_only_fail(d_adf));

  wire sf_any    = sf_v | walk_kill;  // anything that makes an in-flight walk's context stale
  wire i_discard = i_stale | sf_any;  // result of a walk overlapping an sfence / satp write is dropped
  wire d_discard = d_stale | sf_any;
  wire i_fill_go = ptw_resp_valid && !owner_d && !ptw_resp_fault && !i_discard;
  wire d_fill_go = ptw_resp_valid &&  owner_d && !ptw_resp_fault && !d_discard;

  sv32_tlb #(.ENTRIES(I_ENTRIES)) u_itlb (
    .clk, .rst_n, .lk_vpn(i_va[31:12]), .lk_asid(satp_asid),
    .hit(i_hit), .hit_idx(i_hit_idx), .hit_ppn(i_hit_ppn), .hit_super(i_hit_super), .hit_flags(i_hit_flags),
    .fill_v(i_fill_go), .fill_vpn(ptw_resp_vpn), .fill_asid(satp_asid), .fill_ppn(ptw_resp_ppn),
    .fill_super(ptw_resp_super), .fill_flags(ptw_resp_flags),
    .inv_v(i_inv), .inv_idx(i_hit_idx),
    .sf_v, .sf_va_v, .sf_vpn(sf_va[31:12]), .sf_asid_v, .sf_asid);
  sv32_tlb #(.ENTRIES(D_ENTRIES)) u_dtlb (
    .clk, .rst_n, .lk_vpn(d_va[31:12]), .lk_asid(satp_asid),
    .hit(d_hit), .hit_idx(d_hit_idx), .hit_ppn(d_hit_ppn), .hit_super(d_hit_super), .hit_flags(d_hit_flags),
    .fill_v(d_fill_go), .fill_vpn(ptw_resp_vpn), .fill_asid(satp_asid), .fill_ppn(ptw_resp_ppn),
    .fill_super(ptw_resp_super), .fill_flags(ptw_resp_flags),
    .inv_v(d_inv), .inv_idx(d_hit_idx),
    .sf_v, .sf_va_v, .sf_vpn(sf_va[31:12]), .sf_asid_v, .sf_asid);
  /* verilator lint_off UNUSEDSIGNAL */
  wire _unused2 = &{1'b0, i_hit_super, d_hit_super, i_hit_ppn[21:20], d_hit_ppn[21:20]};
  /* verilator lint_on UNUSEDSIGNAL */

  // Instruction-side decisions
  wire i_active   = i_req_valid && i_xlate_en && !i_flt_q;
  wire i_ok_hit   = i_active && i_hit && i_pok;
  wire i_perm_flt = i_active && i_hit && !i_pok && !i_adf;
  wire i_adf_hit  = i_active && i_hit && !i_pok &&  i_adf;     // D4
  assign i_inv       = i_adf_hit && !i_issued && !i_stale;
  assign i_need_walk = i_active && (!i_hit || i_adf_hit) && !i_issued;

  assign i_fault = i_req_valid && i_xlate_en && (i_flt_q || i_perm_flt);
  assign i_cause = i_flt_q ? i_flt_cause_q : CAUSE_INSTR_PF;
  assign i_done  = i_req_valid && (!i_xlate_en || i_ok_hit || i_fault);
  assign i_pa    = i_xlate_en ? {i_hit_ppn[19:0], i_va[11:0]} : i_va;

  // Data-side decisions
  wire d_active   = d_req_valid && d_xlate_en && !d_flt_q;
  wire d_ok_hit   = d_active && d_hit && d_pok;
  wire d_perm_flt = d_active && d_hit && !d_pok && !d_adf;
  wire d_adf_hit  = d_active && d_hit && !d_pok &&  d_adf;     // D4
  assign d_inv       = d_adf_hit && !d_issued && !d_stale;
  assign d_need_walk = d_active && (!d_hit || d_adf_hit) && !d_issued;

  assign d_fault = d_req_valid && d_xlate_en && (d_flt_q || d_perm_flt);
  assign d_cause = d_flt_q ? d_flt_cause_q : fault_cause(d_acc);
  assign d_done  = d_req_valid && (!d_xlate_en || d_ok_hit || d_fault);
  assign d_pa    = d_xlate_en ? {d_hit_ppn[19:0], d_va[11:0]} : d_va;

  // ---------- state ----------
  wire i_granted = grant_valid && !grant_d;
  wire d_granted = grant_valid &&  grant_d;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      i_issued <= 1'b0; d_issued <= 1'b0; i_stale <= 1'b0; d_stale <= 1'b0;
      i_flt_q <= 1'b0; d_flt_q <= 1'b0; i_flt_cause_q <= '0; d_flt_cause_q <= '0;
    end else begin
      // issue tracking
      if (i_granted) i_issued <= 1'b1;
      if (d_granted) d_issued <= 1'b1;
      if (ptw_resp_valid) begin
        if (!owner_d) begin
          i_issued <= 1'b0; i_stale <= 1'b0;
          if (ptw_resp_fault && !i_discard) begin i_flt_q <= 1'b1; i_flt_cause_q <= ptw_resp_cause; end
        end else begin
          d_issued <= 1'b0; d_stale <= 1'b0;
          if (ptw_resp_fault && !d_discard) begin d_flt_q <= 1'b1; d_flt_cause_q <= ptw_resp_cause; end
        end
      end
      // sfence during a walk: mark result stale (set after the resp clear so a same-cycle resp is also discarded)
      if (sf_any) begin
        if ((i_issued && !(ptw_resp_valid && !owner_d)) || i_granted) i_stale <= 1'b1;
        if ((d_issued && !(ptw_resp_valid &&  owner_d)) || d_granted) d_stale <= 1'b1;
      end
      // fault latch released when the request drops
      if (!i_req_valid) i_flt_q <= 1'b0;
      if (!d_req_valid) d_flt_q <= 1'b0;
    end
  end

  // ---------- B9c: walk generation check (debug; independent of the i_stale/d_stale flags) ----------
  logic [7:0] gen_q, walk_gen_q;
  wire        gen_bad = (i_fill_go || d_fill_go) && ((walk_gen_q != gen_q) || sf_any);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      gen_q <= 8'd0; walk_gen_q <= 8'd0; dbg_stale_drop_cnt <= 32'd0; dbg_stale_fill_cnt <= 32'd0;
    end else begin
      if (sf_any)      gen_q <= gen_q + 8'd1;
      if (grant_valid) walk_gen_q <= gen_q;        // generation the walk starts under
      if (ptw_resp_valid && (owner_d ? d_discard : i_discard)) dbg_stale_drop_cnt <= dbg_stale_drop_cnt + 32'd1;
      if (gen_bad) begin
        dbg_stale_fill_cnt <= dbg_stale_fill_cnt + 32'd1;
`ifndef SYNTHESIS
`ifndef SV32_FORMAL_PROPS
        $display("B9C_ASSERT: TLB fill from a stale walk (walk gen %0d, current %0d, kill %0d)", walk_gen_q, gen_q, sf_any);
`endif
`endif
      end
    end
  end

`ifdef SV32_FORMAL_PROPS
  // ---- formal-only properties (Yosys read_verilog -formal -DSV32_FORMAL_PROPS); caller contract is assumed in formal/mmu_top_formal.sv ----
  reg f_init = 1'b1;
  always @(posedge clk) f_init <= 1'b0;
  wire f_ok = !f_init && rst_n;
  // (1) a finished, fault-free translation (paging on) is always a TLB hit that passes the permission check
  always @* if (f_ok && i_done && !i_fault && i_xlate_en) a_i_done_ok: assert (i_hit && i_pok);
  always @* if (f_ok && d_done && !d_fault && d_xlate_en) a_d_done_ok: assert (d_hit && d_pok);
  // (2) a faulting page walk leaves nothing cached for that VA
  always @* if (f_ok && i_req_valid && i_xlate_en && i_flt_q) a_i_flt_no_entry: assert (!i_hit);
  always @* if (f_ok && d_req_valid && d_xlate_en && d_flt_q) a_d_flt_no_entry: assert (!d_hit);
  // (3) only valid, readable-or-executable, accessed, aligned leaves are ever cached
  wire f_flags_ok = ptw_resp_flags[0] && ptw_resp_flags[6] && (ptw_resp_flags[1] || ptw_resp_flags[3])
                    && !(ptw_resp_flags[2] && !ptw_resp_flags[1]) && (!ptw_resp_super || ptw_resp_ppn[9:0] == 10'd0);
  always @* if (f_ok && i_fill_go) a_i_fill: assert (f_flags_ok && ptw_resp_flags[3]);
  always @* if (f_ok && d_fill_go) a_d_fill: assert (f_flags_ok);
  always @* if (f_ok && d_fill_go && d_store) a_d_fill_store: assert (ptw_resp_flags[2] && ptw_resp_flags[7]);
  // (4) every cached entry has A=1 (see SV32_FORMAL_A_INV in the TLB) so the I side never sees a D4 case
  always @* if (f_ok) a_i_no_adf: assert (!i_adf_hit);
  // (5) an sfence overlapping a walk (any cycle from grant to response) means that walk fills nothing and latches no fault
  reg f_sfd_i, f_sfd_d, f_sf_flt_i, f_sf_flt_d, f_p_iflt, f_p_dflt;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin f_sfd_i <= 1'b0; f_sfd_d <= 1'b0; f_sf_flt_i <= 1'b0; f_sf_flt_d <= 1'b0; f_p_iflt <= 1'b0; f_p_dflt <= 1'b0; end
    else begin
      if (ptw_resp_valid && !owner_d) f_sfd_i <= 1'b0; else if (i_granted) f_sfd_i <= sf_any; else if (sf_any && i_issued) f_sfd_i <= 1'b1;
      if (ptw_resp_valid &&  owner_d) f_sfd_d <= 1'b0; else if (d_granted) f_sfd_d <= sf_any; else if (sf_any && d_issued) f_sfd_d <= 1'b1;
      f_sf_flt_i <= ptw_resp_valid && !owner_d && ptw_resp_fault && (f_sfd_i || sf_any);
      f_sf_flt_d <= ptw_resp_valid &&  owner_d && ptw_resp_fault && (f_sfd_d || sf_any);
      f_p_iflt <= i_flt_q; f_p_dflt <= d_flt_q;
    end
  end
  always @* if (f_ok && i_fill_go) a_i_no_stale_fill: assert (!f_sfd_i && !sf_any);
  always @* if (f_ok && d_fill_go) a_d_no_stale_fill: assert (!f_sfd_d && !sf_any);
  // (6) B9c: the generation counter agrees with the stale flags: no fill ever happens under a different generation
  always @* if (f_ok) a_no_gen_mismatch: assert (!gen_bad);
  always @* if (f_ok && f_sf_flt_i && !f_p_iflt) a_i_no_stale_fault: assert (!i_flt_q);
  always @* if (f_ok && f_sf_flt_d && !f_p_dflt) a_d_no_stale_fault: assert (!d_flt_q);
`ifdef SV32_FORMAL_PROVE_HELPERS
  // Helper invariants for unbounded k-induction (proved from reset; zero new assumptions)
  always @* if (f_ok) begin
    a_h_i_flt_xl:   assert (!(i_flt_q && i_req_valid && !i_xlate_en));
    a_h_d_flt_xl:   assert (!(d_flt_q && d_req_valid && !d_xlate_en));
    a_h_i_flt_iss:  assert (!(i_flt_q && i_issued));
    a_h_d_flt_iss:  assert (!(d_flt_q && d_issued));
    a_h_i_iss_arb:  assert (i_issued == (arb_busy && !owner_d));
    a_h_d_iss_arb:  assert (d_issued == (arb_busy &&  owner_d));
    a_h_arb_ptw:    assert (arb_busy == !ptw_req_ready);
    a_h_i_st_iss:   assert (!i_stale || i_issued);
    a_h_d_st_iss:   assert (!d_stale || d_issued);
    a_h_i_stale_eq: assert (i_stale == f_sfd_i);
    a_h_d_stale_eq: assert (d_stale == f_sfd_d);
    a_h_gen_sync:   assert (!((i_issued && !i_stale) || (d_issued && !d_stale)) || (walk_gen_q == gen_q));
    a_h_i_iss_req:  assert (!(i_issued && !i_stale) || (i_req_valid && i_xlate_en && !i_hit && ptw_resp_vpn == i_va[31:12]));
    a_h_d_iss_req:  assert (!(d_issued && !d_stale) || (d_req_valid && d_xlate_en && !d_hit && ptw_resp_vpn == d_va[31:12]));
  end
`endif
  // D4 history (for covers)
  reg f_d4_d;
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) f_d4_d <= 1'b0; else if (!d_req_valid) f_d4_d <= 1'b0; else if (d_inv) f_d4_d <= 1'b1;
  end
  always @* begin
    if (f_ok && i_fill_go) c_i_fill: cover (1);
    if (f_ok && d_fill_go) c_d_fill: cover (1);
    if (f_ok && f_d4_d && d_xlate_en && d_done && !d_fault) c_d4_rewalk_ok: cover (1);
    if (f_ok && f_d4_d && d_xlate_en && d_req_valid && d_flt_q) c_d4_rewalk_fault: cover (1);
    if (f_ok && ptw_resp_valid && !owner_d && !ptw_resp_fault && (f_sfd_i || sf_any)) c_sf_discard_i: cover (1);
    if (f_ok && ptw_resp_valid &&  owner_d && !ptw_resp_fault && (f_sfd_d || sf_any)) c_sf_discard_d: cover (1);
    if (f_ok && i_need_walk && d_need_walk) c_both_need_walk: cover (1);
    if (f_ok && i_req_valid && i_xlate_en && i_flt_q) c_i_walk_fault: cover (1);
    if (f_ok && d_req_valid && d_xlate_en && d_flt_q) c_d_walk_fault: cover (1);
    if (f_ok && d_req_valid && d_perm_flt) c_d_perm_fault: cover (1);
    if (f_ok && d_req_valid && d_xlate_en && d_done && !d_fault && d_store) c_d_store_ok: cover (1);
  end
`endif
endmodule
// SPDX-License-Identifier: Apache-2.0
