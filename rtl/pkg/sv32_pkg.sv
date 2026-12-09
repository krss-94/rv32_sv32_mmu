// Sv32 constants and helper functions. Written from docs/arch_spec.md.
// verilator lint_off UNUSEDPARAM
// verilator lint_off UNUSEDSIGNAL
package sv32_pkg;
  // access types
  localparam logic [1:0] ACC_LOAD  = 2'd0;
  localparam logic [1:0] ACC_STORE = 2'd1;
  localparam logic [1:0] ACC_FETCH = 2'd2;

  // exception causes
  localparam logic [3:0] CAUSE_INSTR_PF = 4'd12;
  localparam logic [3:0] CAUSE_LOAD_PF  = 4'd13;
  localparam logic [3:0] CAUSE_STORE_PF = 4'd15;

  // PTE flag bit positions (pte[7:0] = D A G U X W R V)
  localparam int F_V = 0, F_R = 1, F_W = 2, F_X = 3, F_U = 4, F_G = 5, F_A = 6, F_D = 7;

  function automatic logic [3:0] fault_cause(input logic [1:0] acc);
    case (acc)
      ACC_FETCH: fault_cause = CAUSE_INSTR_PF;
      ACC_STORE: fault_cause = CAUSE_STORE_PF;
      default:   fault_cause = CAUSE_LOAD_PF;
    endcase
  endfunction

  // Access allowed ignoring A/D (privilege + R/W/X rules only).
  function automatic logic perm_rwx_ok(input logic [7:0] f, input logic [1:0] acc,
                                       input logic eff_s, input logic sum, input logic mxr);
    logic u_ok, acc_ok;
    if (eff_s) u_ok = f[F_U] ? ((acc != ACC_FETCH) && sum) : 1'b1;
    else       u_ok = f[F_U];
    case (acc)
      ACC_FETCH: acc_ok = f[F_X];
      ACC_STORE: acc_ok = f[F_W];
      default:   acc_ok = f[F_R] | (mxr & f[F_X]);
    endcase
    perm_rwx_ok = u_ok & acc_ok;
  endfunction

  // Full Svade permission check.
  function automatic logic perm_ok(input logic [7:0] f, input logic [1:0] acc,
                                   input logic eff_s, input logic sum, input logic mxr);
    perm_ok = perm_rwx_ok(f, acc, eff_s, sum, mxr) & f[F_A] & ((acc != ACC_STORE) | f[F_D]);
  endfunction

  // Fails only because of A/D bits.
  function automatic logic only_ad_fail(input logic [7:0] f, input logic [1:0] acc,
                                        input logic eff_s, input logic sum, input logic mxr);
    only_ad_fail = perm_rwx_ok(f, acc, eff_s, sum, mxr) & ~perm_ok(f, acc, eff_s, sum, mxr);
  endfunction
endpackage
// verilator lint_on UNUSEDSIGNAL
// verilator lint_on UNUSEDPARAM
// SPDX-License-Identifier: Apache-2.0
