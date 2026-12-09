#!/usr/bin/env bash
# Per-property check of sv32_mmu_top: each in-RTL assert is run ALONE (all others turned into no-ops) so a failure names the property.
# usage: run_props.sh [depth] [dp|rr] [only-label ...]
set -u; cd "$(dirname "$0")"; HERE=$PWD
D=${1:-30}; ARB=${2:-dp}; shift 2 2>/dev/null; ONLY="$*"; fail=0
mkdir -p gen/props
# CONTRACT=0 drops the page-table-consistency assumption (reproduces the multi-match counterexamples)
[ "${CONTRACT:-1}" = 1 ] && CONTRACT="-DSV32_FORMAL_TABLES_CONSISTENT" || CONTRACT=""
labs=$( (python3 cover_variant.py gen/sv32_mmu_top.sv --list-asserts; python3 cover_variant.py ../rtl/mmu/sv32_tlb.sv --list-asserts) )
for l in $labs; do
  if [ -n "$ONLY" ] && ! echo " $ONLY " | grep -q " $l "; then continue; fi
  d=gen/props/${ARB}_$l; rm -rf $d; mkdir -p $d
  python3 cover_variant.py gen/sv32_mmu_top.sv --keep $l $d/top.sv
  python3 cover_variant.py ../rtl/mmu/sv32_tlb.sv --keep $l $d/tlb.sv
  python3 cover_variant.py mmu_top_formal.sv --keep $l $d/w.sv     # contract assumptions stay (they are assume())
  F="-DSV32_FORMAL_PROPS"; [ $ARB = rr ] && W="-DARB_RR" || W=""
  { echo "[options]"; echo "mode bmc"; echo "depth $D"; echo "[engines]"; echo "abc bmc3"; echo "[script]"
    echo "read_verilog -formal -sv $F sv32_perm.sv"; echo "read_verilog -formal -sv $F sv32_ptw.sv"
    echo "read_verilog -formal -sv $F -DSV32_FORMAL_NO_SAME_TAG -DSV32_FORMAL_A_INV $CONTRACT tlb.sv"
    echo "read_verilog -formal -sv $F sv32_ptw_arb.sv"; echo "read_verilog -formal -sv $F top.sv"; echo "read_verilog -formal -sv $F $W w.sv"
    echo "prep -top mmu_top_formal"; echo "async2sync"; echo "memory_map"; echo "opt -fast"
    echo "[files]"; echo "$HERE/gen/sv32_perm.sv"; echo "$HERE/gen/sv32_ptw.sv"; echo "tlb.sv"; echo "$HERE/../rtl/mmu/sv32_ptw_arb.sv"; echo "top.sv"; echo "w.sv"; } > $d/p.sby
  (cd $d && sby -f p.sby >/tmp/props_${ARB}_$l.log 2>&1)
  aig=$d/p/model/design_aiger.aig
  [ -f $aig ] || { echo "PROP_MODEL_ERROR $ARB/$l"; fail=1; continue; }
  r=$(cd $d/p && timeout ${BMC_TIMEOUT:-120} yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; bmc3 -F $D -v" 2>&1 | grep -E "No output asserted|asserted in frame" | tail -1)
  case "$r" in *"No output asserted"*) echo "PROP_HOLDS   $ARB/$l  (BMC $D)";; *"asserted in frame"*) echo "PROP_FAILS   $ARB/$l  (${r##*frame })"; fail=1;; *) echo "PROP_NO_RESULT $ARB/$l"; fail=1;; esac
done
exit $fail
# SPDX-License-Identifier: Apache-2.0
