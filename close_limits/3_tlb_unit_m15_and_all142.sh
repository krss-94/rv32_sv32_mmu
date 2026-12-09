#!/usr/bin/env bash
# EXPECTED (reproduced in the Claude sandbox, yosys 0.33 / verilator 5.020): clean PASS checks=150; m15 FAIL; 135 of 142 killed; survivors = rows 120,124,130,134,137,141,142 (proven equivalent).
# Runs tb_tlb_open against (a) m15 (rr_ptr stuck) and (b) ALL 142 yosys mutations of $procmux$1001 and $procmux$760. Needs yosys + verilator. ~20 s per mutant.
set -uo pipefail
REPO=${REPO:-$HOME/rv32_sv32_mmu}; cd "$REPO"
mkdir -p verif/mcy/tlb/database && ( cd verif/mcy/tlb/database && printf 'read_verilog -sv ../../../../rtl/mmu/sv32_tlb.sv\nprep -top sv32_tlb\nwrite_rtlil design.il\n' > g.ys && yosys -q g.ys >/dev/null 2>&1 )
echo "clean:"; bash verif/mcy/tlb/open2/run_tb_open.sh 0
W=$(mktemp -d); cp rtl/mmu/sv32_tlb.sv $W/m15.sv
sed -i "s/rr_ptr <= rr_ptr + IDXW'(1)/rr_ptr <= rr_ptr/" $W/m15.sv; grep -q "rr_ptr <= rr_ptr;" $W/m15.sv || { echo "m15 sed failed"; exit 2; }
( cd $W && sed -i 's/^module sv32_tlb #/module sv32_tlb #/' m15.sv && verilator --binary --timing -Wno-fatal --top-module tb_tlb_open m15.sv $REPO/rtl/pkg/sv32_pkg.sv $REPO/tb/tlb/tb_tlb_open.sv > b.log 2>&1; ./obj_dir/Vtb_tlb_open | grep -E 'FAIL|TLB_OPEN' | head -3 ) ; echo "(m15: FAIL lines above = killed at unit level)"
for r in $(seq 1 142); do printf "%s " $r; bash verif/mcy/tlb/open2/run_tb_open.sh $r 2>&1 | tail -1; rm -rf /tmp/tmp.*; done | tee /tmp/tlb_all142.txt
echo "survivors (bench printed PASS) -- EXPECT exactly rows 120 124 130 134 137 141 142 (proven equivalent):"; grep "PASS" /tmp/tlb_all142.txt | cut -d" " -f1 | tr "\n" " "; echo
