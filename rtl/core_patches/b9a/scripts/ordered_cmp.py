#!/usr/bin/env python3
"""Ordered lockstep compare: (pc, reg, value) register commits and (addr, value) stores,
in commit order, from 0x80000000. Only valid with FUSION_EN=0 (fusion changes commit count).
usage: ordered_cmp.py spike.raw rtl.raw"""
import sys, re
C = re.compile(r'^core\s+0:\s+\d+\s+(0x[0-9a-f]+)\s+\(0x[0-9a-f]+\)\s+(.*)$')
R = re.compile(r'\b(x[0-9]+) +0x([0-9a-f]+)')
M = re.compile(r'mem 0x([0-9a-f]+) 0x([0-9a-f]+)')
def load(p):
    regs, mems, on = [], [], False
    for l in open(p):
        m = C.match(l.rstrip('\n'))
        if not m: continue
        pc = int(m.group(1), 16)
        on = on or pc == 0x80000000
        if not on: continue
        regs += [(hex(pc), r, int(v, 16)) for r, v in R.findall(m.group(2))]
        mems += [(int(a, 16), int(v, 16)) for a, v in M.findall(m.group(2))]
    return regs, mems
s, r = load(sys.argv[1]), load(sys.argv[2])
for name, a, b in (("reg", s[0], r[0]), ("mem", s[1], r[1])):
    if a != b:
        i = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        print(f"ORDERED DIVERGE {name} #{i}: spike={a[i:i+3]} rtl={b[i:i+3]} (len {len(a)} vs {len(b)})"); sys.exit(1)
if not s[0]: print("EMPTY"); sys.exit(1)
print(f"ordered ok regs={len(s[0])} mem={len(s[1])}")
