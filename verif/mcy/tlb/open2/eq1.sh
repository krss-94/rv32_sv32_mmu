#!/bin/bash
n=$1; w=/tmp/bm/w$n; cd $w
cat > e.ys <<EOF
read_rtlil r.il
read_rtlil m.il
proc
equiv_make t_r t_m eq
hierarchy -top eq
async2sync
equiv_simple -seq 3
equiv_induct -seq 3
equiv_status
EOF
timeout 200 yosys -q -l elog e.ys >/dev/null 2>&1
if grep -q 'Equivalence successfully proven' elog; then echo "$n EQUIV-PROVEN(unbounded induction)"; else echo "$n NOT-PROVEN $(grep -c 'failed' elog)"; fi
