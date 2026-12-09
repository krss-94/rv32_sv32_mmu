#!/usr/bin/env bash
# Concurrent SVA (sva/) under Verilator --assert: clean runs on tb_mmu_top (both arbiter modes) and tb_mmu_d4, then two planted RTL
# mutants that the assertions must catch. SVA is simulation-only (Yosys 0.33 cannot read it); formal uses formal/*.sv.
set -e; cd "$(dirname "$0")/.."; R=$PWD; B=$R/build/sva; rm -rf $B; mkdir -p $B
SRC="rtl/pkg/sv32_pkg.sv rtl/mmu/sv32_perm.sv rtl/mmu/sv32_tlb.sv rtl/mmu/sv32_ptw.sv rtl/mmu/sv32_ptw_arb.sv rtl/mmu/sv32_mmu_top.sv"
vb() { # dir top rtl-root tb extra...
  local d=$B/$1 top=$2 root=$3 tb=$4; shift 4; mkdir -p $d
  local files=""; for f in $SRC; do files="$files $root/${f#rtl/}"; done
  (cd $d && verilator --binary --timing --assert -Wno-fatal --top-module $top "$@" $files $R/sva/sv32_mmu_sva.sv $R/sva/mmu_bind.sv $R/$tb >b.log 2>&1) || { head -10 $d/b.log; exit 1; }
}
for A in 0 1; do
  vb top$A tb_mmu_top $R/rtl tb/mmu/tb_mmu_top.sv -GARB_MODE=$A; python3 tb/mmu/gen_mmu_vectors.py 1 3000 $B/top$A >/dev/null
  (cd $B/top$A && ./obj_dir/Vtb_mmu_top 2>&1 | tee run.out | grep -E "MMU_TOP|Assertion"); grep -q PASS $B/top$A/run.out; ! grep -q "Assertion failed" $B/top$A/run.out
done
vb d4 tb_mmu_d4 $R/rtl tb/mmu/tb_mmu_d4.sv; (cd $B/d4 && ./obj_dir/Vtb_mmu_d4 2>&1 | tee run.out | grep -E "MMU_D4|Assertion"); grep -q PASS $B/d4/run.out; ! grep -q "Assertion failed" $B/d4/run.out
mutant() { # name tb top sed-expr
  local n=$1 tb=$2 top=$3; rm -rf $B/$n; mkdir -p $B/$n; cp -r $R/rtl $B/$n/rtl
  sed -i "$4" $B/$n/rtl/mmu/sv32_mmu_top.sv; cmp -s $R/rtl/mmu/sv32_mmu_top.sv $B/$n/rtl/mmu/sv32_mmu_top.sv && { echo "$n: sed did not apply"; exit 1; }
  vb $n/x $top $B/$n/rtl $tb; [ $top = tb_mmu_top ] && python3 tb/mmu/gen_mmu_vectors.py 1 1500 $B/$n/x >/dev/null
  (cd $B/$n/x && ./obj_dir/V$top 2>&1 | grep -oE "Assertion failed in [A-Za-z0-9_.]+" | sort -u | sed "s/^/$n CAUGHT: /") | tee $B/$n/out; grep -q CAUGHT $B/$n/out
}
mutant mut_i_cause tb/mmu/tb_mmu_top.sv tb_mmu_top 's/: CAUSE_INSTR_PF;/: 4'"'"'d13;/'
mutant mut_d_bypass tb/mmu/tb_mmu_d4.sv tb_mmu_d4 's/: d_va;$/: {d_va[31:12], 12'"'"'d0};/'
echo "SVA: clean runs PASS, 2/2 planted mutants caught"
# SPDX-License-Identifier: Apache-2.0
