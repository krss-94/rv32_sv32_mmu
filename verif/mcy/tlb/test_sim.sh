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
# yosys prep bakes in ENTRIES=4 and drops the parameter that the benches override: put it back (both benches use 4)
sed -i 's/^module sv32_tlb(/module sv32_tlb #(parameter ENTRIES = 4) (/' mutated.v
# two benches, mutant is COVERED if either fails: directed, then random replay (N=4, seed 11)
verilator --binary --timing -Wno-fatal --top-module tb_tlb mutated.v $REPO/tb/tlb/tb_tlb.sv >build.log 2>&1 || { echo "1 ERROR" > output.txt; exit 0; }
timeout 60 ./obj_dir/Vtb_tlb > sim.out 2>&1
verdict TLB_DIRECTED
if grep -q PASS output.txt; then
  python3 $REPO/tb/tlb/gen_vectors.py 11 12000 4 vec.txt >/dev/null
  mkdir -p r && cd r && verilator --binary --timing -Wno-fatal --top-module tb_tlb_replay -GN=4 ../mutated.v $REPO/tb/tlb/tb_tlb_replay.sv >build.log 2>&1 || { echo "1 ERROR" > ../output.txt; exit 0; }
  cp ../vec.txt . && timeout 100 ./obj_dir/Vtb_tlb_replay > ../sim.out 2>&1; cd ..
  verdict TLB_REPLAY
fi
exit 0
