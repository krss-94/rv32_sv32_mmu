#!/usr/bin/env bash
# Hand-planted PTW mutants: the formal wrapper (BMC depth 24) must FAIL on each.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=/tmp/ptw_mut; rm -rf $T; mkdir -p $T
declare -A SED
SED[p1_no_misalign_check]="s/r_fault <= misal || !perm_okay;/r_fault <= !perm_okay;/"
SED[p2_no_reserved_check]="s/if (!pte_v || pte_rsv) begin/if (!pte_v) begin/"
SED[p3_no_perm_check]="s/r_fault <= misal || !perm_okay;/r_fault <= misal;/"
SED[p4_l0_uses_vpn1]="s/(lvl1 || state == S_RD1) ? vpn1 : vpn0/1'b1 ? vpn1 : vpn0/"
SED[p5_super_flag_wrong]="s/r_super <= lvl1;/r_super <= 1'b0;/"
SED[p6_nonleaf_l0_ok]="s/r_fault <= 1'b1; state <= S_RESP;             \/\/ non-leaf at level 0/r_fault <= 1'b0; state <= S_RESP;/"
SED[p7_cause_always_load]="s/resp_cause  = r_fault ? fault_cause(acc_q) : 4'd0;/resp_cause  = r_fault ? 4'd13 : 4'd0;/"
SED[p8_extra_read]="s/S_RD0: begin nreads <= nreads + 2'd1; state <= S_WAIT0; end/S_RD0: begin nreads <= nreads + 2'd2; state <= S_WAIT0; end/"
for m in "${!SED[@]}"; do
  d=$T/$m; mkdir -p $d/rtl/mmu $d/rtl/pkg $d/formal/gen $d/scripts
  sed "${SED[$m]}" $ROOT/rtl/mmu/sv32_ptw.sv > $d/rtl/mmu/sv32_ptw.sv
  if cmp -s $d/rtl/mmu/sv32_ptw.sv $ROOT/rtl/mmu/sv32_ptw.sv; then echo "$m: MUTATION_NOT_APPLIED"; continue; fi
  cp $ROOT/rtl/pkg/sv32_pkg.sv $d/rtl/pkg/; cp $ROOT/rtl/mmu/sv32_perm.sv $d/rtl/mmu/; cp $ROOT/scripts/flatten_pkg.py $d/scripts/
  (cd $d && python3 scripts/flatten_pkg.py rtl/pkg/sv32_pkg.sv formal/gen rtl/mmu/sv32_perm.sv rtl/mmu/sv32_ptw.sv)
  cp $ROOT/formal/ptw.sby $ROOT/formal/ptw_formal.sv $ROOT/formal/run_abc.sh $d/formal/
  r=$(cd $d/formal && ./run_abc.sh ptw.sby bmc 24 2>&1 | tail -1)
  if echo "$r" | grep -q "No output asserted"; then echo "$m: SURVIVED  <-- weak property"; else echo "$m: KILLED  [$(echo $r | cut -c1-95)]"; fi
done
