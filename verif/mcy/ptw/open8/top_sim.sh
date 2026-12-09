#!/usr/bin/env bash
# usage: top_sim.sh <id>   (0 = control).  Runs mmu_d4 + mmu_top (cfg 0 3 40 0, seeds 1,2; cfg 1 3 40 20 seed 1) with mutated PTW
set -u; i=$1; R=/home/claude/rv32_final; W=/tmp/ms/$i; rm -rf $W; mkdir -p $W; cd $W
cp /tmp/mf/$i/formal/gen/sv32_ptw.sv ptw_m.sv
MMU="$R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_tlb.sv $W/ptw_m.sv $R/rtl/mmu/sv32_ptw_arb.sv $R/rtl/mmu/sv32_mmu_top.sv"
mkdir d4 && (cd d4 && verilator --binary --timing -Wno-fatal --top-module tb_mmu_d4 $MMU $R/tb/mmu/tb_mmu_d4.sv >b.log 2>&1 && ./obj_dir/Vtb_mmu_d4 | grep MMU_D4 | head -2 | sed "s/^/[$i d4] /")
for CFG in "0 3 40 0 1" "0 3 40 0 2" "1 3 40 20 1" "1 1 100000 0 2"; do set -- $CFG; n=t$1$2$3k$4_$5; mkdir $n
 (cd $n && verilator --binary --timing -Wno-fatal --top-module tb_mmu_top -GARB_MODE=$1 -GLATMAX=$2 -GSFENCE_EVERY=$3 -GKILL_EVERY=$4 $MMU $R/tb/mmu/tb_mmu_top.sv >b.log 2>&1 && python3 $R/tb/mmu/gen_mmu_vectors.py $5 3000 . >/dev/null && ./obj_dir/Vtb_mmu_top | grep MMU_TOP | head -1 | sed "s/^/[$i $n] /"); done
