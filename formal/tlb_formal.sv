// Formal wrapper for sv32_tlb (ENTRIES=2). One symbolic lookup tag (t_vpn,t_asid) is shadowed.
//  default (G0): fills on t_vpn are non-global, asid=t_asid.   MODE_G1: fills on t_vpn are global.
//  MODE_INV: invalidate-by-index allowed (shadow off).    Superpage fills are excluded (checked by replay/directed sims).
module tlb_formal (input logic clk, input logic rst_n,
  input logic fill_v, input logic [19:0] fill_vpn, input logic [8:0] fill_asid, input logic [21:0] fill_ppn, input logic [7:0] fill_flags,
  input logic inv_v, input logic [0:0] inv_idx,
  input logic sf_v, input logic sf_va_v, input logic [19:0] sf_vpn, input logic sf_asid_v, input logic [8:0] sf_asid);
  (* anyconst *) wire [19:0] t_vpn;
  (* anyconst *) wire [8:0]  t_asid;
  wire hit, hit_super; wire [0:0] hit_idx; wire [21:0] hit_ppn; wire [7:0] hit_flags;
  sv32_tlb #(.ENTRIES(2)) dut (.clk(clk), .rst_n(rst_n), .lk_vpn(t_vpn), .lk_asid(t_asid),
    .hit(hit), .hit_idx(hit_idx), .hit_ppn(hit_ppn), .hit_super(hit_super), .hit_flags(hit_flags),
    .fill_v(fill_v), .fill_vpn(fill_vpn), .fill_asid(fill_asid), .fill_ppn(fill_ppn), .fill_super(1'b0), .fill_flags(fill_flags),
    .inv_v(inv_v), .inv_idx(inv_idx), .sf_v(sf_v), .sf_va_v(sf_va_v), .sf_vpn(sf_vpn), .sf_asid_v(sf_asid_v), .sf_asid(sf_asid));

  reg init = 1;
  always @(posedge clk) init <= 0;
  always @* if (init) assume (!rst_n); else assume (rst_n);
  always @* if (init) assume (!fill_v && !inv_v && !sf_v);

  wire tag_fill = fill_v && (fill_vpn == t_vpn);
`ifdef MODE_G1
  always @* if (tag_fill) assume (fill_flags[5]);
`else
  always @* if (tag_fill) assume (!fill_flags[5] && fill_asid == t_asid);
`endif
  wire fill_seen = tag_fill;
`ifndef MODE_INV
  always @* assume (!inv_v);
`endif

  // ---- shadow of the tracked entry ----
  reg sh_v; reg [21:0] sh_ppn; reg [7:0] sh_f;
  wire va_m = (t_vpn == sf_vpn);
  wire as_m = !sh_f[5] && (t_asid == sf_asid);
  wire sf_kill = (!sf_va_v && !sf_asid_v) ? 1'b1 : (sf_va_v && !sf_asid_v) ? va_m :
                 (!sf_va_v && sf_asid_v) ? as_m : (va_m && as_m);
  initial begin sh_v = 0; sh_ppn = 0; sh_f = 0; end
  always @(posedge clk) begin
    if (sf_v) begin if (sf_kill) sh_v <= 1'b0; end
    else if (fill_seen) begin sh_v <= 1'b1; sh_ppn <= fill_ppn; sh_f <= fill_flags; end
  end

  // previous-cycle snapshot
  reg p_valid, p_hit, p_sf, p_sf_va, p_sf_as, p_fill, p_inv, p_g, p_va_m, p_as_eq;
  reg [0:0] p_hidx, p_iidx; reg [21:0] p_fppn; reg [7:0] p_ff;
  initial begin p_valid = 0; p_hit = 0; p_sf = 0; p_sf_va = 0; p_sf_as = 0; p_fill = 0; p_inv = 0; p_g = 0; p_va_m = 0; p_as_eq = 0;
                p_hidx = 0; p_iidx = 0; p_fppn = 0; p_ff = 0; end
  always @(posedge clk) begin
    p_valid <= rst_n; p_hit <= hit; p_g <= hit_flags[5]; p_hidx <= hit_idx;
    p_sf <= sf_v; p_sf_va <= sf_va_v; p_sf_as <= sf_asid_v; p_va_m <= (t_vpn == sf_vpn); p_as_eq <= (t_asid == sf_asid);
    p_fill <= fill_seen; p_fppn <= fill_ppn; p_ff <= fill_flags; p_inv <= inv_v; p_iidx <= inv_idx;
  end

`ifndef MODE_INV
  always @* if (rst_n && !init) a_sound: assert (!hit || (sh_v && hit_ppn == sh_ppn && hit_flags == sh_f && !hit_super));
  always @* if (p_valid && p_fill && !p_sf) a_fill_visible: assert (hit && hit_ppn == p_fppn && hit_flags == p_ff);
  always @* if (p_valid && p_sf && !p_sf_va && !p_sf_as) a_flush_all: assert (!hit);
  always @* if (p_valid && p_sf && p_sf_va && !p_sf_as && p_va_m) a_flush_va: assert (!hit);
  always @* if (p_valid && p_sf && !p_sf_va && p_sf_as && p_as_eq && !p_fill) a_flush_asid: assert (!hit || hit_flags[5]);
  always @* if (p_valid && p_sf && p_sf_va && p_sf_as && p_as_eq && p_va_m && !p_fill) a_flush_both: assert (!hit || hit_flags[5]);
  always @* if (p_valid && p_hit && p_g && p_sf && !p_sf_va && p_sf_as) a_global_survives: assert (hit);
`else
  always @* if (p_valid && p_hit && p_inv && !p_sf && p_iidx == p_hidx) a_inv_kills: assert (!hit);
`endif
  always @* begin
    if (rst_n && !init) c_hit: cover (hit);
    if (p_valid && p_sf && !p_sf_va && p_sf_as && p_as_eq && p_hit) c_asid_flush_seen: cover (!hit);
    if (p_valid && p_hit && p_g && p_sf && !p_sf_va && p_sf_as) c_global_survive: cover (hit);
    if (p_valid && p_hit && p_inv && !p_sf && p_iidx == p_hidx) c_inv: cover (!hit);
    if (p_valid && p_hit && p_sf && !p_sf_va && !p_sf_as) c_flush_all_seen: cover (!hit);
    if (p_valid && p_hit && p_sf && p_sf_va && !p_sf_as && p_va_m) c_flush_va_seen: cover (!hit);
    if (p_valid && p_hit && p_sf && p_sf_va && p_sf_as && p_va_m && p_as_eq) c_flush_both_seen: cover (!hit);
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
