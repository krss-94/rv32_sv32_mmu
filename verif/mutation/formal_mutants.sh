#!/usr/bin/env bash
# Hand-planted TLB mutants: the formal wrapper (BMC) must FAIL on every one (shows the properties are not vacuous).
# usage: formal_mutants.sh [depth]   Output: one line per mutant, KILLED / SURVIVED.
set -u
D=${1:-12}; ROOT=$(cd "$(dirname "$0")/../.." && pwd); T=/tmp/tlb_mut; rm -rf $T; mkdir -p $T
declare -A SED MODE
SED[m1_flush_all_ignored]="s/2'b00:   sf_kill\[i\] = 1'b1;/2'b00:   sf_kill[i] = 1'b0;/";           MODE[m1_flush_all_ignored]=g0_bmc
SED[m2_asid_kills_global]="s/as_m = !e_g\[i\] \&\& (e_asid\[i\] == sf_asid);/as_m = (e_asid[i] == sf_asid);/"; MODE[m2_asid_kills_global]=g1_bmc
SED[m3_global_not_matching]="s/(e_g\[i\] || (e_asid\[i\] == lk_asid))/(e_asid[i] == lk_asid)/";      MODE[m3_global_not_matching]=g1_bmc
SED[m4_fill_wrong_ppn_slot]="s/e_ppn\[victim\]   <= fill_ppn;/e_ppn[0] <= fill_ppn;/";                 MODE[m4_fill_wrong_ppn_slot]=g0_bmc
SED[m5_inv_wrong_index]="s/e_v\[inv_idx\] <= 1'b0;/e_v[~inv_idx] <= 1'b0;/";                           MODE[m5_inv_wrong_index]=inv_bmc
SED[m6_sfence_va_ignored]="s/2'b10:   sf_kill\[i\] = va_m;/2'b10:   sf_kill[i] = 1'b0;/";               MODE[m6_sfence_va_ignored]=g0_bmc
for m in "${!SED[@]}"; do
  d=$T/$m; mkdir -p $d/rtl/mmu $d/formal
  sed "${SED[$m]}" $ROOT/rtl/mmu/sv32_tlb.sv > $d/rtl/mmu/sv32_tlb.sv
  if cmp -s $d/rtl/mmu/sv32_tlb.sv $ROOT/rtl/mmu/sv32_tlb.sv; then echo "$m: MUTATION_NOT_APPLIED"; continue; fi
  cp $ROOT/formal/tlb.sby $ROOT/formal/tlb_formal.sv $ROOT/formal/run_abc.sh $d/formal/
  r=$(cd $d/formal && ./run_abc.sh tlb.sby ${MODE[$m]} $D 2>&1 | tail -1)
  if echo "$r" | grep -q "No output asserted"; then echo "$m: SURVIVED  <-- weak property"; else echo "$m: KILLED  [$(echo $r | cut -c1-90)]"; fi
done
