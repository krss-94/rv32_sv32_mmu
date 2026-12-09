#!/usr/bin/env bash
# Prove every formal cover reachable. perm: sby cover mode (z3). arb/ptw/tlb: z3 stalls (TLB) and sby's abc wrapper is broken
# in Yosys 0.33, so each cover label is turned into assert(!cover) (cover_variant.py) and yosys-abc BMC must find a counterexample.
# usage: run_covers.sh [depth-arb depth-ptw depth-tlb]
set -u; cd "$(dirname "$0")"; HERE=$PWD
DA=${1:-12}; DP=${2:-24}; DT=${3:-20}; fail=0
check() { # name wrapper(sv) top sby-src-files "extra read flags" depth label
  local name=$1 wrap=$2 top=$3 srcs=$4 flags=$5 depth=$6 lab=$7
  local d=gen/cov/${name}_$lab; rm -rf $d; mkdir -p $d
  python3 cover_variant.py $wrap $d/w.sv $lab
  { echo "[options]"; echo "mode bmc"; echo "depth $depth"; echo "[engines]"; echo "abc bmc3"; echo "[script]"
    for s in $srcs; do echo "read_verilog -formal -sv $(basename $s)"; done
    echo "read_verilog -formal -sv $flags w.sv"; echo "prep -top $top"; echo "async2sync"; echo "memory_map"; echo "opt -fast"
    echo "[files]"; for s in $srcs; do echo "$HERE/$s"; done; echo "w.sv"; } > $d/c.sby
  (cd $d && sby -f c.sby >/tmp/cov_${name}_$lab.log 2>&1)
  local aig=$d/c/model/design_aiger.aig
  [ -f $aig ] || { echo "$name/$lab: MODEL_ERROR"; fail=1; return; }
  local r=$(cd $d/c && timeout 200 yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; bmc3 -F $depth -v" 2>&1 | grep -E "No output asserted|asserted in frame" | tail -1)
  case "$r" in *"asserted in frame"*) echo "COVER_REACHED   $name/$lab  (${r##*frame })";; *) echo "COVER_UNREACHED $name/$lab  depth=$depth :: ${r:-no result}"; fail=1;; esac
}
if [ "${COVERS:-all}" = all ]; then
# perm: native cover mode
sby -f perm.sby cover >/tmp/cov_perm.log 2>&1 && echo "COVER_REACHED   perm/all $(grep -c 'cover' perm_cover/engine_0/trace*.vcd 2>/dev/null | wc -l) traces: $(grep -E 'Reached cover statement' /tmp/cov_perm.log | wc -l) statements" || { echo "perm cover FAIL"; fail=1; }
for l in $(python3 cover_variant.py arb_formal.sv --list); do
  check arb_dp arb_formal.sv arb_formal ../rtl/mmu/sv32_ptw_arb.sv "" $DA $l
  check arb_rr arb_formal.sv arb_formal ../rtl/mmu/sv32_ptw_arb.sv "-DARB_RR" $DA $l
done
for l in $(python3 cover_variant.py ptw_formal.sv --list); do check ptw ptw_formal.sv ptw_formal "gen/sv32_perm.sv gen/sv32_ptw.sv" "" $DP $l; done
for l in $(python3 cover_variant.py tlb_formal.sv --list); do
  case $l in c_inv) M="-DMODE_INV"; n=tlb_inv;; c_global_survive) M="-DMODE_G1"; n=tlb_g1;; *) M=""; n=tlb_g0;; esac
  check $n tlb_formal.sv tlb_formal ../rtl/mmu/sv32_tlb.sv "$M" $DT $l
done
fi
# --- in-RTL covers (sv32_tlb.sv and sv32_mmu_top.sv under SV32_FORMAL_PROPS): the label's file AND every other file go through cover_variant ---
checkx() { # name wrapper top "srcs" "rtl-defines" depth label
  local name=$1 wrap=$2 top=$3 srcs=$4 defs=$5 depth=$6 lab=$7
  local d=gen/cov/${name}_$lab; rm -rf $d; mkdir -p $d
  python3 cover_variant.py $wrap $d/$wrap $lab
  { echo "[options]"; echo "mode bmc"; echo "depth $depth"; echo "[engines]"; echo "abc bmc3"; echo "[script]"
    for s in $srcs; do python3 cover_variant.py $s $d/$(basename $s) $lab; echo "read_verilog -formal -sv $defs $(basename $s)"; done
    echo "read_verilog -formal -sv $defs $wrap"; echo "prep -top $top"; echo "async2sync"; echo "memory_map"; echo "opt -fast"
    echo "[files]"; for s in $srcs; do echo "$(basename $s)"; done; echo "$wrap"; } > $d/c.sby
  (cd $d && sby -f c.sby >/tmp/cov_${name}_$lab.log 2>&1)
  local aig=$d/c/model/design_aiger.aig
  [ -f $aig ] || { echo "$name/$lab: MODEL_ERROR"; fail=1; return; }
  local r=$(cd $d/c && timeout ${COV_TIMEOUT:-250} yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; bmc3 -F $depth -v" 2>&1 | grep -E "No output asserted|asserted in frame" | tail -1)
  case "$r" in *"asserted in frame"*) echo "COVER_REACHED   $name/$lab  (${r##*frame })";; *) echo "COVER_UNREACHED $name/$lab  depth=$depth :: ${r:-no result}"; fail=1;; esac
}
DM=${4:-22}
TOPSRC="gen/sv32_perm.sv gen/sv32_ptw.sv ../rtl/mmu/sv32_tlb.sv ../rtl/mmu/sv32_ptw_arb.sv gen/sv32_mmu_top.sv"
TOPDEF="-DSV32_FORMAL_PROPS -DSV32_FORMAL_NO_SAME_TAG -DSV32_FORMAL_A_INV -DSV32_FORMAL_TABLES_CONSISTENT"
case "${COVERS:-all}" in
  tlbp|all) for l in $(python3 cover_variant.py ../rtl/mmu/sv32_tlb.sv --list); do checkx tlbp tlb_struct_formal.sv tlb_struct_formal "../rtl/mmu/sv32_tlb.sv" "-DSV32_FORMAL_PROPS" $DT $l; done;; esac
case "${COVERS:-all}" in
  top|all) mkdir -p gen/cov; for l in $(python3 cover_variant.py gen/sv32_mmu_top.sv --list); do
             ( checkx top_dp mmu_top_formal.sv mmu_top_formal "$TOPSRC" "$TOPDEF" $DM $l > gen/cov/out_top_$l.txt 2>&1 ) &
           done; wait
           for l in $(python3 cover_variant.py gen/sv32_mmu_top.sv --list); do cat gen/cov/out_top_$l.txt; done
           grep -q -E "UNREACHED|MODEL_ERROR" gen/cov/out_top_*.txt && fail=1;; esac
exit $fail
# SPDX-License-Identifier: Apache-2.0
