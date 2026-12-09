#!/usr/bin/env bash
# B10b: Spike-only quick run of the plain (UART-free) builds. usage (from sw/mmu): SPIKE=<spike> bash run_spike.sh [test ...]
SPIKE=${SPIKE:-spike}; B=build; mkdir -p $B/run; P=0; F=0
ts=${@:-$(ls $B/t_*.elf | xargs -n1 basename | sed 's/\.elf$//')}
for t in $ts; do
  timeout 120 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x20000 --instructions=3000000 -l --log-commits $B/$t.elf 2>$B/run/$t.sraw >/dev/null
  x31=$(grep -o 'x31 0x[0-9a-f]*' $B/run/$t.sraw | tail -1 | cut -d' ' -f2); x30=$(grep -o 'x30 0x[0-9a-f]*' $B/run/$t.sraw | tail -1 | cut -d' ' -f2)
  if [ "$((x31))" = "$((0x600d))" ]; then P=$((P+1)); echo "PASS $t"; else F=$((F+1)); echo "FAIL $t x31=$x31 x30(first failing line, valid only on FAIL)=$x30"; fi
done
echo "=== SPIKE PASS=$P FAIL=$F ==="
# SPDX-License-Identifier: Apache-2.0
