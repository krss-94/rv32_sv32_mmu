#!/usr/bin/env bash
# B10b: Spike vs RTL for a chosen subset (same checks as run_smoke.sh, but only the named tests).
# usage (from sw/mmu): CORE=<core root> SPIKE=<spike> SIM=<sim> [CYCLES=..] bash run_rtl.sh t_a t_b ...
set -u
CORE=${CORE:?}; SPIKE=${SPIKE:-spike}; SIM=$(realpath "${SIM:?}"); CYC=${CYCLES:-2000000}; B=${BUILD:-build}; O=$B/run; mkdir -p $O; P=0; F=0
for t in "$@"; do ok=1; msg=""
  timeout 120 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x20000 --instructions=3000000 -l --log-commits $B/$t.elf 2>$O/$t.sraw
  python3 $CORE/harness/spike_normalize.py $O/$t.sraw | sort > $O/$t.snorm
  grep -q '^x31 0x600d' $O/$t.snorm || { ok=0; msg="$msg spike-not-pass;"; }
  TB_TRACE=1 timeout 280 $SIM $B/$t.bin $CYC 2>$O/$t.err >$O/$t.rraw
  python3 $CORE/harness/spike_normalize.py $O/$t.rraw > $O/$t.rfinal; sort $O/$t.rfinal > $O/$t.rnorm
  grep -q '^x31 0x600d' $O/$t.rnorm || { ok=0; msg="$msg rtl-not-pass(x30=$(grep '^x30 ' $O/$t.rnorm));"; }
  diff -q $O/$t.snorm $O/$t.rnorm >/dev/null || { ok=0; msg="$msg final-state-differs;"; }
  timeout 280 $SIM $B/uart/$t.bin $CYC 2>&1 >/dev/null | tr -d '\n' | grep -o 'UART: .' | sed 's/^UART: //' | tr -d '\n' | sed 's/F$//' > $O/$t.uart
  grep -q "^PASS $t" $O/$t.uart || { ok=0; msg="$msg no-UART-PASS(got: $(head -c 80 $O/$t.uart));"; }
  rm -f $O/$t.sraw $O/$t.rraw
  if [ $ok = 1 ]; then P=$((P+1)); echo "PASS $t"; else F=$((F+1)); echo "FAIL $t$msg"; diff $O/$t.snorm $O/$t.rnorm | head -4; fi
done
echo "=== RTL-vs-SPIKE PASS=$P FAIL=$F ==="; [ $F = 0 ]
# SPDX-License-Identifier: Apache-2.0
