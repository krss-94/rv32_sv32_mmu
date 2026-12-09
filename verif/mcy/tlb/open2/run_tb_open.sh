#!/bin/bash
# Builds tb_tlb_open against the clean RTL (must PASS), and optionally against one mutant row of cellmut.txt (must FAIL).
# usage: run_tb_open.sh [row]   (run from repo root; needs yosys + verilator; light: ~10 s per build, 1 core)
set -e
REPO=$(pwd); W=$(mktemp -d); cd $W
DES=${DES:-$REPO/verif/mcy/tlb/database/design.il}   # from `mcy init` in verif/mcy/tlb
row=${1:-0}
if [ "$row" = 0 ]; then printf "read_rtlil $DES\nwrite_verilog -norename mutated.v\n" > m.ys
else printf "read_rtlil $DES\n$(sed -n ${row}p $REPO/verif/mcy/tlb/open2/cellmut.txt)\nwrite_verilog -norename mutated.v\n" > m.ys; fi
yosys -q m.ys >/dev/null
sed -i 's/^module sv32_tlb(/module sv32_tlb #(parameter ENTRIES = 4) (/' mutated.v
verilator --binary --timing -Wno-fatal --top-module tb_tlb_open mutated.v $REPO/tb/tlb/tb_tlb_open.sv >b.log 2>&1
./obj_dir/Vtb_tlb_open | grep -E 'FAIL|TLB_OPEN' | head -3
