#!/bin/bash
exec 2>&1
set -x
REPO=$(cd $PRJDIR/../../.. && pwd)
bash $SCRIPTS/create_mutated.sh || { echo "1 ERROR" > output.txt; exit 0; }
verdict() { # $1 = token printed by the bench
  l=$(grep "$1" sim.out | tail -1)
  if echo "$l" | grep -q PASS; then echo "1 PASS" > output.txt
  elif echo "$l" | grep -q FAIL; then echo "1 FAIL" > output.txt
  else echo "1 ERROR" > output.txt; fi
}
# yosys prep drops the PA_W parameter that tb_ptw overrides: put it back
sed -i 's/^module sv32_ptw(/module sv32_ptw #(parameter PA_W = 32) (/' mutated.v
python3 $REPO/tb/ptw/gen_ptw_vectors.py 1 4000 . >/dev/null
verilator --binary --timing -Wno-fatal --top-module tb_ptw -GLATMAX=1 $REPO/rtl/pkg/sv32_pkg.sv mutated.v $REPO/tb/ptw/tb_ptw.sv >build.log 2>&1 || { echo "1 ERROR" > output.txt; exit 0; }
timeout 100 ./obj_dir/Vtb_ptw > sim.out 2>&1
verdict PTW_VECTORS
exit 0
