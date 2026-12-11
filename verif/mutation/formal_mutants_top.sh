#!/usr/bin/env bash
# Planted bugs in sv32_mmu_top (applied to the flattened formal copy): the top-level formal run (in-RTL properties) must FAIL on each.
# usage: formal_mutants_top.sh [depth]
set -u
D=${1:-24}; ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=/tmp/top_mut; rm -rf $T; mkdir -p $T
declare -A SED
SED[t1_d4_inv_disabled]="s/assign d_inv       = d_adf_hit \&\& !d_issued \&\& !d_stale;/assign d_inv       = 1'b0;/"
SED[t2_stale_discard_removed]="s/wire d_discard = d_stale | sf_any;/wire d_discard = 1'b0;/"
SED[t3_fill_on_fault]="s/wire d_fill_go = ptw_resp_valid \&\&  owner_d \&\& !ptw_resp_fault \&\& !d_discard;/wire d_fill_go = ptw_resp_valid \&\&  owner_d \&\& !d_discard;/"
SED[t4_stale_not_set_at_grant]="s/if ((d_issued \&\& !(ptw_resp_valid \&\&  owner_d)) || d_granted) d_stale <= 1'b1;/if ((d_issued \&\& !(ptw_resp_valid \&\&  owner_d))) d_stale <= 1'b1;/"
SED[t5_d_perm_ignored]="s/wire d_ok_hit   = d_active \\&\\& d_hit \\&\\& d_pok;/wire d_ok_hit   = d_active \\&\\& d_hit;/"  # (the I-side twin is an equivalent mutant: perm_flt already faults it, and I never sees A/D-only fails)
SED[t6_store_walks_as_load]="s/wire \[1:0\]  w_acc     = grant_d ? (d_store ? ACC_STORE : ACC_LOAD) : ACC_FETCH;/wire [1:0]  w_acc     = grant_d ? ACC_LOAD : ACC_FETCH;/"
SED[t7_fault_latch_on_stale]="s/if (ptw_resp_fault \&\& !i_discard) begin i_flt_q/if (ptw_resp_fault) begin i_flt_q/"
run_one() { m=$1; d=$T/$m; mkdir -p $d; cp -r $ROOT/formal $d/formal; ln -s $ROOT/rtl $d/rtl
  sed -i "${SED[$m]}" $d/formal/gen/sv32_mmu_top.sv
  if cmp -s $d/formal/gen/sv32_mmu_top.sv $ROOT/formal/gen/sv32_mmu_top.sv; then echo "$m: MUTATION_NOT_APPLIED"; return; fi
  r=$(cd $d/formal && BMC_TIMEOUT=200 ./run_abc.sh mmu_top.sby dp $D 2>&1 | tail -1)
  if echo "$r" | grep -q "No output asserted"; then echo "$m: SURVIVED  <-- weak property"; else echo "$m: KILLED  [$(echo $r | cut -c1-80)]"; fi; }
for m in "${!SED[@]}"; do run_one $m & done; wait
