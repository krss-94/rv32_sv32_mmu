// Combinational Sv32 permission check on a leaf PTE.
module sv32_perm (
  input  logic [7:0] pte_flags,   // D A G U X W R V
  input  logic [1:0] acc,         // 0 load, 1 store, 2 fetch
  input  logic       eff_s,       // effective privilege: 1 = S, 0 = U
  input  logic       sum,
  input  logic       mxr,
  output logic       ok,
  output logic       ad_only_fail
);
  import sv32_pkg::*;
  assign ok           = perm_ok(pte_flags, acc, eff_s, sum, mxr);
  assign ad_only_fail = only_ad_fail(pte_flags, acc, eff_s, sum, mxr);
endmodule
// SPDX-License-Identifier: Apache-2.0
