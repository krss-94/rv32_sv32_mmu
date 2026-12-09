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
python3 $REPO/tb/perm/gen_perm_expected.py perm_expected.mem
verilator --binary --timing -Wno-fatal --top-module tb_perm mutated.v $REPO/tb/perm/tb_perm.sv >build.log 2>&1 || { echo "1 ERROR" > output.txt; exit 0; }
timeout 60 ./obj_dir/Vtb_perm > sim.out 2>&1
verdict PERM_EXHAUSTIVE
exit 0
