#!/bin/bash
# usage: run1.sh <lineno in cellmut.txt> <depth>
n=$1; D=${2:-6}; w=/tmp/bm/w$n; rm -rf $w; mkdir -p $w; cd $w
mut=$(sed -n "${n}p" /tmp/bm/cellmut.txt)
DES=/tmp/r/z/rv32_sv32_mmu/verif/mcy/tlb/database/design.il
cat > r.ys <<EOF
read_rtlil $DES
hierarchy -top sv32_tlb
flatten
opt_clean
rename sv32_tlb t_r
write_rtlil r.il
EOF
cat > m.ys <<EOF
read_rtlil $DES
$mut
hierarchy -top sv32_tlb
flatten
opt_clean
rename sv32_tlb t_m
write_rtlil m.il
EOF
yosys -q r.ys >/dev/null 2>&1; yosys -q m.ys >/dev/null 2>&1
cat > s.ys <<EOF
read_rtlil r.il
read_rtlil m.il
miter -equiv -flatten t_r t_m miter
hierarchy -top miter
async2sync
opt
sat -seq $D -set-init-zero -prove trigger 0 -verify -timeout 300 -show-inputs
EOF
timeout 400 yosys -q -l log s.ys >/dev/null 2>&1
if grep -q 'SUCCESS' log; then echo "$n EQUIV<=$D"; elif grep -q 'FAIL' log; then echo "$n DIFF"; else echo "$n TIMEOUT"; fi
