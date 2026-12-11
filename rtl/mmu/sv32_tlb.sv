// Fully-associative Sv32 TLB. Replacement: first invalid entry, else round-robin.
// Priority at the update port: sfence > invalidate-by-index > fill.
module sv32_tlb #(
  parameter int ENTRIES = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  // combinational lookup
  input  logic [19:0] lk_vpn,
  input  logic [8:0]  lk_asid,
  output logic        hit,
  output logic [$clog2(ENTRIES)-1:0] hit_idx,
  output logic [21:0] hit_ppn,      // superpage: {ppn[21:10], lk_vpn[9:0]}
  output logic        hit_super,
  output logic [7:0]  hit_flags,    // D A G U X W R V
  // fill
  input  logic        fill_v,
  input  logic [19:0] fill_vpn,
  input  logic [8:0]  fill_asid,
  input  logic [21:0] fill_ppn,
  input  logic        fill_super,
  input  logic [7:0]  fill_flags,
  // invalidate one entry (rule D4)
  input  logic        inv_v,
  input  logic [$clog2(ENTRIES)-1:0] inv_idx,
  // sfence.vma
  input  logic        sf_v,
  input  logic        sf_va_v,      // rs1 != x0
  input  logic [19:0] sf_vpn,
  input  logic        sf_asid_v,    // rs2 != x0
  input  logic [8:0]  sf_asid
);
  localparam int IDXW = $clog2(ENTRIES);

  logic [ENTRIES-1:0] e_v, e_super, e_g;
  logic [8:0]  e_asid  [ENTRIES];
  logic [19:0] e_vpn   [ENTRIES];
  logic [21:0] e_ppn   [ENTRIES];
  logic [7:0]  e_flags [ENTRIES];
  logic [IDXW-1:0] rr_ptr;

  // ---------------- lookup ----------------
  logic [ENTRIES-1:0] match;
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      match[i] = e_v[i]
               && (e_g[i] || (e_asid[i] == lk_asid))
               && (e_super[i] ? (e_vpn[i][19:10] == lk_vpn[19:10]) : (e_vpn[i] == lk_vpn));
    end
  end

  always_comb begin
    hit       = |match;
    hit_idx   = '0;
    hit_ppn   = '0;
    hit_super = 1'b0;
    hit_flags = '0;
    for (int i = ENTRIES - 1; i >= 0; i--) begin   // lowest index wins
      if (match[i]) begin
        hit_idx   = IDXW'(i);
        hit_super = e_super[i];
        hit_flags = e_flags[i];
        hit_ppn   = e_super[i] ? {e_ppn[i][21:10], lk_vpn[9:0]} : e_ppn[i];
      end
    end
  end

  // ---------------- fill target ----------------
  logic [ENTRIES-1:0] same_tag;
  logic               have_same, have_free;
  logic [IDXW-1:0]    same_idx, free_idx, victim;
  wire                fill_g = fill_flags[5];
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      same_tag[i] = e_v[i] && (e_super[i] == fill_super) && (e_g[i] == fill_g)
                  && (fill_g || (e_asid[i] == fill_asid))
                  && (fill_super ? (e_vpn[i][19:10] == fill_vpn[19:10]) : (e_vpn[i] == fill_vpn));
    end
    have_same = |same_tag;
    have_free = !(&e_v);
    same_idx  = '0;
    free_idx  = '0;
    for (int i = ENTRIES - 1; i >= 0; i--) begin
      if (same_tag[i]) same_idx = IDXW'(i);
      if (!e_v[i])     free_idx = IDXW'(i);
    end
    victim = have_same ? same_idx : (have_free ? free_idx : rr_ptr);
  end

  // ---------------- sfence match ----------------
  logic [ENTRIES-1:0] sf_kill;
  always_comb begin
    for (int i = 0; i < ENTRIES; i++) begin
      logic va_m, as_m;
      va_m = e_super[i] ? (e_vpn[i][19:10] == sf_vpn[19:10]) : (e_vpn[i] == sf_vpn);
      as_m = !e_g[i] && (e_asid[i] == sf_asid);
      unique case ({sf_va_v, sf_asid_v})
        2'b00:   sf_kill[i] = 1'b1;
        2'b10:   sf_kill[i] = va_m;
        2'b01:   sf_kill[i] = as_m;
        default: sf_kill[i] = va_m && as_m;
      endcase
    end
  end

  // ---------------- state update ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      e_v <= '0; e_super <= '0; e_g <= '0; rr_ptr <= '0;
      for (int i = 0; i < ENTRIES; i++) begin
        e_asid[i] <= '0; e_vpn[i] <= '0; e_ppn[i] <= '0; e_flags[i] <= '0;
      end
    end else if (sf_v) begin
      for (int i = 0; i < ENTRIES; i++) if (sf_kill[i]) e_v[i] <= 1'b0;
    end else if (inv_v) begin
      e_v[inv_idx] <= 1'b0;
    end else if (fill_v) begin
      e_v[victim]     <= 1'b1;
      e_super[victim] <= fill_super;
      e_g[victim]     <= fill_g;
      e_asid[victim]  <= fill_asid;
      e_vpn[victim]   <= fill_vpn;
      e_ppn[victim]   <= fill_ppn;
      e_flags[victim] <= fill_flags;
      if (!have_same && !have_free) rr_ptr <= rr_ptr + IDXW'(1);
    end
  end

`ifdef SV32_FORMAL_PROPS
  // ---- formal-only properties (Yosys read_verilog -formal -DSV32_FORMAL_PROPS; invisible to Verilator/synthesis) ----
  reg f_init = 1'b1;
  always @(posedge clk) f_init <= 1'b0;
  wire f_ok  = !f_init && rst_n;
  wire f_upd = fill_v && !sf_v && !inv_v;                 // a fill is actually applied this cycle
  // replacement policy: same tag -> overwrite it; else a free slot; else the round-robin victim
  always @* if (f_ok && f_upd && have_same)                 a_victim_same: assert (same_tag[victim]);
  always @* if (f_ok && f_upd && !have_same && have_free)  a_victim_free: assert (!e_v[victim]);
  always @* if (f_ok && f_upd && !have_same && !have_free) a_victim_rr:   assert (victim == rr_ptr);
  // no two valid entries share a tag (same size, same global flag, same VPN, same ASID unless global)
  logic f_dup;
  always @* begin
    f_dup = 1'b0;
    for (int i = 0; i < ENTRIES; i++)
      for (int j = i + 1; j < ENTRIES; j++)
        if (e_v[i] && e_v[j] && e_super[i] == e_super[j] && e_g[i] == e_g[j]
            && (e_g[i] || e_asid[i] == e_asid[j])
            && (e_super[i] ? (e_vpn[i][19:10] == e_vpn[j][19:10]) : (e_vpn[i] == e_vpn[j])))
          f_dup = 1'b1;
  end
  always @* if (f_ok) a_no_dup: assert (!f_dup);
  // an applied invalidate-by-index leaves that entry invalid in the next cycle
  reg f_p_inv; reg [IDXW-1:0] f_p_idx;
  initial begin f_p_inv = 1'b0; f_p_idx = '0; end
  always @(posedge clk) begin f_p_inv <= inv_v && !sf_v; f_p_idx <= inv_idx; end
  always @* if (f_ok && f_p_inv) a_inv_clears: assert (!e_v[f_p_idx]);
`ifdef SV32_FORMAL_TABLES_CONSISTENT
  // SOFTWARE CONTRACT (RISC-V priv spec: page-table changes need sfence.vma): a walk result never overlaps a DIFFERENT cached entry
  // that could match the same lookup (same VA range and same ASID context, or either side global).
  logic f_ovl;
  always @* begin
    f_ovl = 1'b0;
    for (int i = 0; i < ENTRIES; i++)
      if (e_v[i] && !same_tag[i] && (e_g[i] || fill_g || e_asid[i] == fill_asid)
          && ((e_super[i] || fill_super) ? (e_vpn[i][19:10] == fill_vpn[19:10]) : (e_vpn[i] == fill_vpn)))
        f_ovl = 1'b1;
  end
  always @* if (f_ok && f_upd) m_tables_consistent: assume (!f_ovl);
`ifdef SV32_FORMAL_PROVE_HELPERS
  logic f_pair_ovl;
  always @* begin
    f_pair_ovl = 1'b0;
    for (int i = 0; i < ENTRIES; i++)
      for (int j = i + 1; j < ENTRIES; j++)
        if (e_v[i] && e_v[j]
            && (e_g[i] || e_g[j] || e_asid[i] == e_asid[j])
            && ((e_super[i] || e_super[j]) ? (e_vpn[i][19:10] == e_vpn[j][19:10]) : (e_vpn[i] == e_vpn[j])))
          f_pair_ovl = 1'b1;
  end
  always @* if (f_ok) a_no_ovl: assert (!f_pair_ovl);
`endif
`endif
`ifdef SV32_FORMAL_NO_SAME_TAG
  // used with sv32_mmu_top: a fill never lands on a tag that is already cached
  always @* if (f_ok && f_upd) a_no_same_tag_fill: assert (!have_same);
`endif
`ifdef SV32_FORMAL_A_INV
  // every valid entry has A=1 (used with sv32_mmu_top, whose fills require A=1)
  logic f_bad_a;
  always @* begin
    f_bad_a = 1'b0;
    for (int i = 0; i < ENTRIES; i++) if (e_v[i] && !e_flags[i][6]) f_bad_a = 1'b1;
  end
  always @* if (f_ok) a_entry_a1: assert (!f_bad_a);
`endif
  always @* begin
    if (f_ok && f_upd && !have_same && !have_free) c_replace_full: cover (1);
    if (f_ok && f_upd && !have_same && !have_free && rr_ptr == IDXW'(ENTRIES - 1)) c_rr_wrap: cover (1);
    if (f_ok && f_upd && have_same) c_same_tag_fill: cover (1);
  end
`endif
endmodule
// SPDX-License-Identifier: Apache-2.0
