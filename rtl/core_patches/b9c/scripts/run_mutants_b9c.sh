#!/bin/bash
# B9c mutants: one planted bug at a time in the core (rtl/core_top_pipelined.sv) or the MMU top, rebuild, run stage_sfence
# against the cached Spike traces of a good run. A mutant is KILLED if any test fails.
# usage: REPO=<rv32_sv32_mmu> WC=<good core copy with b8b+b9a+b9b+b9c applied, tests in sw/test/stage_sfence> GOODOUT=<dir of a good run's OUT>
#        SPIKE=.. GCC=.. OBJCOPY=.. run_mutants_b9c.sh [mutant names...]
set -u
REPO=${REPO:?}; WC=${WC:?}; GOODOUT=${GOODOUT:?}; HERE=$(cd "$(dirname "$0")" && pwd); LOG=${LOG:-/tmp/b9c_mutants.log}
declare -A FILE SEDX
m() { FILE[$1]=$2; SEDX[$1]=$3; }
m no_kill        core 's/\.walk_kill(ex_satp_wr)/.walk_kill(1'"'"'b0)/'
m satp_noflush   core 's/wire ex_flush_next = ex_satp_wr || mmu_sfence_valid;/wire ex_flush_next = mmu_sfence_valid;/'
m sfence_noflush core 's/wire ex_flush_next = ex_satp_wr || mmu_sfence_valid;/wire ex_flush_next = ex_satp_wr;/'
m sfence_va_off  core 's/\.sf_va_v(!mmu_sfence_rs1_x0)/.sf_va_v(1'"'"'b0)/'
m sfence_asid_off core 's/\.sf_asid_v(!mmu_sfence_rs2_x0)/.sf_asid_v(1'"'"'b0)/'
m sfence_va_rs2  core 's/assign mmu_sfence_vaddr  = fwd_a_val;/assign mmu_sfence_vaddr  = fwd_b_val;/'
m stale_not_set  mmu  's/      if (sf_any) begin/      if (1'"'"'b0) begin/'
m kill_not_stale mmu  's/      if (sf_any) begin/      if (sf_v) begin/'
ALL="no_kill satp_noflush sfence_noflush sfence_va_off sfence_asid_off sfence_va_rs2 stale_not_set kill_not_stale"
LIST=${*:-$ALL}; : > $LOG
for n in $LIST; do
  W=/tmp/mw_$n; rm -rf $W /tmp/mr_$n; cp -r $WC $W; mkdir -p /tmp/mr_$n; cp -r $REPO/rtl /tmp/mr_$n/
  if [ ${FILE[$n]} = core ]; then T=$W/rtl/core_top_pipelined.sv; else T=/tmp/mr_$n/rtl/mmu/sv32_mmu_top.sv; fi
  cp $T /tmp/mut_before; sed -i "${SEDX[$n]}" $T
  if cmp -s $T /tmp/mut_before; then echo "$n: MUTATION_NOT_APPLIED" | tee -a $LOG; continue; fi
  (cd $W && REPO=/tmp/mr_$n VEXTRA= bash $REPO/rtl/core_patches/b9b/scripts/wc_build_b9b.sh $W 0 1 1 simM >/tmp/mut_build_$n.log 2>&1) || { echo "$n: BUILD_FAIL" | tee -a $LOG; tail -5 /tmp/mut_build_$n.log; continue; }
  mkdir -p $W/out; cp $GOODOUT/*.snorm $W/out/
  res=$(cd $W && OUT=$W/out SPIKE_CACHED=1 bash $HERE/run_lockstep_sfence.sh $W/simM 2>&1)
  fails=$(echo "$res" | grep '^FAIL' | sed 's/^FAIL \([^ ]*\).*/\1/' | tr '\n' ' ')
  if [ -n "$fails" ]; then echo "$n: KILLED by: $fails" | tee -a $LOG; else echo "$n: SURVIVED" | tee -a $LOG; fi
  echo "$res" | grep -E "^(FAIL|===)" >> $LOG
done
