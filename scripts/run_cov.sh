#!/usr/bin/env bash
# make cov: functional (pyvsc, sampled from monitor traces) + Verilator line/branch/toggle coverage, seeds 101..105.
set -e
cd "$(dirname "$0")/.."; R=$PWD; B=$R/build/cov; rm -rf $B; mkdir -p $B
RTL="$R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_perm.sv $R/rtl/mmu/sv32_tlb.sv $R/rtl/mmu/sv32_ptw.sv $R/rtl/mmu/sv32_ptw_arb.sv $R/rtl/mmu/sv32_mmu_top.sv"
build() { # dir top main.cpp extra...
  local d=$B/$1 top=$2 m=$3; shift 3; mkdir -p $d
  (cd $d && verilator --cc --exe --build --timing -Wno-fatal --coverage-line --coverage-toggle --top-module $top +incdir+$R/tb/cov "$@" $RTL $R/tb/cov/$top.sv $R/tb/cov/$m -o Vcov >build.log 2>&1) || { head -20 $d/build.log; exit 1; }
}
build a0 tb_mmu_cov main.cpp -GARB_MODE=0
build a1 tb_mmu_cov main.cpp -GARB_MODE=1
build d4 tb_mmu_d4_cov main_d4.cpp
TR=""; DAT=""
run() { # name arb seed plusargs...
  local n=$1 a=$2 s=$3; shift 3; local d=$B/run_$n; mkdir -p $d
  local root=${ROOT_PPN:-80010}
  python3 $R/tb/cov/gen_cov_vectors.py $s 12000 $d $root >/dev/null
  (cd $d && $B/a$a/obj_dir/Vcov +trace=trace.txt +root=$root "$@" | grep MMU_TOP | tee run.out)
  grep -q PASS $d/run.out || { echo "FAIL $n"; exit 1; }
  TR="$TR $d/trace.txt"; DAT="$DAT $d/coverage.dat"
}
S=101; for a in 0 1; do for S in 101 102 103 104 105; do
  case $S in 101|104) P="+lat=3 +sf=40";; 102|105) P="+lat=1 +sf=15";; *) P="+lat=3 +sf=100000";; esac
  case $S in 101) ROOT_PPN=80017;; 102) ROOT_PPN=7FFE8;; 103) ROOT_PPN=2AAAA;; 104) ROOT_PPN=55555;; 105) ROOT_PPN=FFF02;; esac
  ROOT_PPN=$ROOT_PPN run s${S}_a$a $a $S $P
done; done
ROOT_PPN=D5559 run dir_asid 0 106 +lat=2 +sf=30 +asid=6          # ASID thrash: switch every ~6-12 cycles
ROOT_PPN=1AAA4 run dir_sfence 1 107 +lat=2 +sf=8 +asid=40        # sfence storm (period 8..15; below ~8 cycles no walk can finish: starvation, not a mismatch)
d=$B/run_d4; mkdir -p $d; (cd $d && $B/d4/obj_dir/Vcov +trace=trace.txt | grep MMU_D4 | tee run.out); grep -q PASS $d/run.out
TR="$TR $d/trace.txt"; DAT="$DAT $d/coverage.dat"
echo "== functional coverage (pyvsc) =="
python3 $R/tb/cov/mmu_cov.py $B/functional $TR | grep -v '^cg.typename' | tee $B/functional.txt
echo "== Verilator coverage (RTL only, merged over all runs) =="
python3 $R/tb/cov/vl_cov_summary.py --list $DAT | tee $B/verilator.txt | grep -v '^MISS'
# SPDX-License-Identifier: Apache-2.0
