#!/usr/bin/env bash
# B10a smoke runner. Spike first (must pass), then the RTL sim; final-state compare via harness/spike_normalize.py of the core repo.
# usage (from sw/mmu): CORE=<core root with harness/> SPIKE=<spike> SIM=<core sim binary> [CYCLES=400000] bash run_smoke.sh
set -u
CORE=${CORE:?core root (has harness/spike_normalize.py)}; SPIKE=${SPIKE:-spike}; SIM=$(realpath "${SIM:?core sim binary}")
CYC=${CYCLES:-400000}; B=build; O=$B/run; mkdir -p $O; P=0; F=0
for elf in $B/t_*.elf; do t=$(basename $elf .elf); ok=1; msg=""
  # 1. Spike on the UART-free build
  timeout 120 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x20000 --instructions=300000 -l --log-commits $elf 2>$O/$t.sraw
  python3 $CORE/harness/spike_normalize.py $O/$t.sraw | sort > $O/$t.snorm
  grep -q '^x31 0x600d' $O/$t.snorm || { ok=0; msg="$msg spike-not-pass;"; }
  # 2. RTL on the same UART-free build (final state), then the UART build for the text
  TB_TRACE=1 $SIM $B/$t.bin $CYC 2>$O/$t.err >$O/$t.rraw
  python3 $CORE/harness/spike_normalize.py $O/$t.rraw > $O/$t.rfinal; sort $O/$t.rfinal > $O/$t.rnorm
  grep -q '^x31 0x600d' $O/$t.rnorm || { ok=0; msg="$msg rtl-not-pass;"; }
  diff -q $O/$t.snorm $O/$t.rnorm >/dev/null || { ok=0; msg="$msg final-state-differs;"; }
  $SIM $B/uart/$t.bin $CYC 2>&1 >/dev/null | tr -d '\n' | grep -o 'UART: .' | sed 's/^UART: //' | tr -d '\n' | sed 's/F$//' > $O/$t.uart  # drop the F of the sim's trailing FINAL line
  grep -q "^PASS $t" $O/$t.uart || { ok=0; msg="$msg no-UART-PASS(got: $(head -c 60 $O/$t.uart));"; }
  rm -f $O/$t.sraw $O/$t.rraw
  if [ $ok = 1 ]; then P=$((P+1)); echo "PASS $t  (spike x31=600d, rtl x31=600d, final state identical, UART: $(head -c 40 $O/$t.uart))"
  else F=$((F+1)); echo "FAIL $t$msg"; diff $O/$t.snorm $O/$t.rnorm | head -6; fi
done
echo "=== SMOKE PASS=$P FAIL=$F ==="; [ $F = 0 ]
# SPDX-License-Identifier: Apache-2.0
