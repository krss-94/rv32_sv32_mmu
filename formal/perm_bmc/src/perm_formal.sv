// Formal wrapper: sv32_perm == independent reference (case-table style, not the pkg function).
module perm_formal (
  input logic [7:0] f, input logic [1:0] acc, input logic eff_s, input logic sum, input logic mxr
);
  wire ok, adf;
  sv32_perm dut(.pte_flags(f), .acc(acc), .eff_s(eff_s), .sum(sum), .mxr(mxr), .ok(ok), .ad_only_fail(adf));

  wire d = f[7], a = f[6], u = f[4], x = f[3], w = f[2], r = f[1];
  wire fetch = (acc == 2'd2);
  wire store = (acc == 2'd1);
  // privilege gate as sum-of-products: U-mode needs U page; S-mode may use S pages always,
  // and U pages only for data accesses with SUM.
  wire gate  = (~eff_s & u) | (eff_s & ~u) | (eff_s & u & ~fetch & sum);
  // rights: fetch needs X; store needs W; load needs R, or X with MXR.
  wire right = fetch ? x : (store ? w : (r | (x & mxr)));
  wire ref_ok  = gate & right & a & (~store | d);
  wire ref_adf = gate & right & ~ref_ok;

  always @* if (acc != 2'd3) begin
    a_ok:  assert (ok  == ref_ok);
    a_adf: assert (adf == ref_adf);
    a_exclusive: assert (!(ok && adf));
  end
  // covers: each outcome class reachable
  always @* begin
    c_ok_load:   cover (acc == 0 && ok);
    c_ok_store:  cover (acc == 1 && ok);
    c_ok_fetch:  cover (acc == 2 && ok);
    c_deny_priv: cover (acc != 3 && right && a && (acc != 1 || d) && !gate && !ok);
    c_deny_rwx:  cover (acc != 3 && gate && !right && !ok && !adf);
    c_adf_a:     cover (acc != 3 && adf && !a);
    c_adf_d:     cover (acc == 1 && adf && a && !d);
    c_sum_use:   cover (acc != 3 && eff_s && u && sum && ok);
    c_mxr_use:   cover (acc == 0 && !r && x && mxr && ok);
  end
endmodule
// SPDX-License-Identifier: Apache-2.0
