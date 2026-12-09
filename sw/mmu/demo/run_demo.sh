#!/usr/bin/env bash
# B10c: run the demo on Spike and on the RTL (same binary), extract both UART logs and compare them byte for byte.
# usage (from sw/mmu/demo, after make): CORE=<core root> SPIKE=<spike> SIM=<FUSION_EN=0 sim> bash run_demo.sh
# Spike has no UART at 0x80000000: its log is rebuilt from the committed stores to that word (RAM there is dead boot code).
set -euo pipefail
SPIKE=${SPIKE:-spike}; SIM=$(realpath "${SIM:?}"); CORE=${CORE:?}; O=build/run; R=../../../docs/results; mkdir -p $O
timeout 200 $SPIKE --isa=rv32im_zicsr_zicclsm --priv=msu -m0x80000000:0x20000 --instructions=3000000 -l --log-commits build/demo.elf 2>$O/spike.raw >/dev/null || true
python3 -I - $O/spike.raw $O/spike.uart <<'PY'
import sys,re
out=bytearray()
for l in open(sys.argv[1],errors='replace'):
    m=re.search(r' mem 0x80000000 0x([0-9a-f]+)',l)
    if m: out.append(int(m.group(1),16)&255)
open(sys.argv[2],'wb').write(out)
PY
timeout 280 $SIM build/demo.bin ${CYCLES:-3000000} 2>$O/rtl.raw >/dev/null || true
python3 -I - $O/rtl.raw $O/rtl.uart <<'PY'
import sys,re
s=open(sys.argv[1],'rb').read()
out=b''.join(re.findall(rb'UART: (.)',s,flags=re.S))
open(sys.argv[2],'wb').write(out)
PY
rm -f $O/spike.raw
grep -a "^B9C_CNT" $O/rtl.raw || true
cp $O/spike.uart $R/b10c_demo_spike.log; cp $O/rtl.uart $R/b10c_demo_rtl.log
grep -q '^PASS demo_demand_paging' $O/spike.uart || { echo "FAIL: no PASS on Spike"; tail -5 $O/spike.uart; exit 1; }
grep -q '^PASS demo_demand_paging' $O/rtl.uart || { echo "FAIL: no PASS on RTL"; tail -5 $O/rtl.uart; exit 1; }
cmp $O/spike.uart $O/rtl.uart || { diff $O/spike.uart $O/rtl.uart | head; echo "FAIL: logs differ"; exit 1; }
echo "=== DEMO PASS: Spike and RTL logs identical ($(wc -l < $O/rtl.uart) lines) ==="
# SPDX-License-Identifier: Apache-2.0
