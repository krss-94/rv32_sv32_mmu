#!/usr/bin/env bash
# Runs every Verilator testbench; fails on any non-PASS line.
set -e
cd "$(dirname "$0")/.."; R=$PWD; B=$R/build; rm -rf $B; mkdir -p $B
run() { # name top extra-args... (sources) ; prints the PASS/FAIL summary line
  local d=$B/$1; shift; local top=$1; shift; mkdir -p $d
  (cd $d && verilator --binary --timing -Wno-fatal --top-module $top "$@" >build.log 2>&1) || { cat $d/build.log | head -20; exit 1; }
}
# 1. perm exhaustive
mkdir -p $B/perm && python3 tb/perm/gen_perm_expected.py $B/perm/perm_expected.mem
run perm tb_perm $R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_perm.sv $R/tb/perm/tb_perm.sv
(cd $B/perm && ./obj_dir/Vtb_perm | grep PERM_EXHAUSTIVE | tee ../perm.out)
# 2. tlb directed
run tlb_dir tb_tlb $R/rtl/mmu/sv32_tlb.sv $R/tb/tlb/tb_tlb.sv
(cd $B/tlb_dir && ./obj_dir/Vtb_tlb | grep TLB_DIRECTED | tee ../tlb_dir.out)
# 3. tlb random replay vs python reference, three sizes, two seeds
for N in 2 4 8; do for S in 11 12; do
  run tlb_$N$S tb_tlb_replay -GN=$N $R/rtl/mmu/sv32_tlb.sv $R/tb/tlb/tb_tlb_replay.sv
  python3 tb/tlb/gen_vectors.py $S 12000 $N $B/tlb_$N$S/vec.txt >/dev/null
  (cd $B/tlb_$N$S && ./obj_dir/Vtb_tlb_replay | grep TLB_REPLAY | tee ../tlb_$N$S.out)
done; done
# 4. ptw vs model: 3 seeds x latency {1,3}
for S in 1 2 3; do for L in 1 3; do
  run ptw_$S$L tb_ptw -GLATMAX=$L $R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_perm.sv $R/rtl/mmu/sv32_ptw.sv $R/tb/ptw/tb_ptw.sv
  python3 tb/ptw/gen_ptw_vectors.py $S 4000 $B/ptw_$S$L >/dev/null
  (cd $B/ptw_$S$L && ./obj_dir/Vtb_ptw | grep PTW_VECTORS | tee ../ptw_$S$L.out)
done; done
# 5. full MMU top: concurrent I/D traffic + random sfence, arbiter modes, latencies
MMU="$R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_perm.sv $R/rtl/mmu/sv32_tlb.sv $R/rtl/mmu/sv32_ptw.sv $R/rtl/mmu/sv32_ptw_arb.sv $R/rtl/mmu/sv32_mmu_top.sv"
for CFG in "0 3 40 0" "1 1 40 0" "0 1 100000 0" "1 3 100000 0" "0 3 100000 15" "1 3 40 20"; do   # 4th field: B9c walk_kill period (0 = off)
  set -- $CFG; A=$1; L=$2; SF=$3; K=$4
  for S in 1 2; do
    n=mmu_$A$L${SF}k${K}_$S
    run $n tb_mmu_top -GARB_MODE=$A -GLATMAX=$L -GSFENCE_EVERY=$SF -GKILL_EVERY=$K $MMU $R/tb/mmu/tb_mmu_top.sv
    python3 tb/mmu/gen_mmu_vectors.py $S 3000 $B/$n >/dev/null
    (cd $B/$n && ./obj_dir/Vtb_mmu_top | grep MMU_TOP | tee ../$n.out)
  done
done
# 6. directed Svade / D4 / bypass / fetch-fault test
run mmu_d4 tb_mmu_d4 $MMU $R/tb/mmu/tb_mmu_d4.sv
(cd $B/mmu_d4 && ./obj_dir/Vtb_mmu_d4 | grep MMU_D4 | tee ../mmu_d4.out)
# 7. PTE flag fidelity through the TLB fill path (B12 follow-up: kills PTW mutants 54/128/148)
run mmu_flags tb_mmu_flags $MMU $R/tb/mmu/tb_mmu_flags.sv
(cd $B/mmu_flags && ./obj_dir/Vtb_mmu_flags | grep MMU_FLAGS | tee ../mmu_flags.out)
if grep -L PASS $B/*.out | grep -q .; then echo "SIM FAILED"; exit 1; fi
echo "ALL SIM PASS ($(ls $B/*.out | wc -l) runs)"
# SPDX-License-Identifier: Apache-2.0
