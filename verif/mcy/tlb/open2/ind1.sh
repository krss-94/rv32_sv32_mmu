#!/bin/bash
# one-step inductive equivalence: shared flop state, compare outputs + next state. usage: ind1.sh <row> [extra-assume-file]
n=$1; w=/tmp/bm/w$n; cd $w
cat > i.ys <<EOF
read_rtlil r.il
read_rtlil m.il
expose -evert-dff t:\$adff t:\$dff
miter -equiv -flatten t_r t_m miter
hierarchy -top miter
opt_expr
opt_clean
sat -prove trigger 0 -verify -timeout 250 -show-inputs -show-outputs
EOF
timeout 280 yosys -q -l ilog i.ys >/dev/null 2>&1
if grep -q 'SUCCESS' ilog; then echo "$n INDUCTIVE-EQUIV (1-step, all states)"; elif grep -q 'FAIL' ilog; then echo "$n STEP-FAIL"; else echo "$n ERR/TO"; fi
