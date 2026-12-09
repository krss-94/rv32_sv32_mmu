"""Generate seeded random op vectors + expected results for tb_tlb_replay.sv (no cocotb needed).
Line format (hex): op vpn asid ppn sup flags idx va_v as_v | exp_hit exp_idx exp_ppn exp_sup exp_flags
op: 0 lookup, 1 fill, 2 sfence, 3 inv"""
import random, sys
from ref_tlb import RefTLB
seed, n_ops, entries, out = int(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
rng = random.Random(seed)
ref = RefTLB(entries)
vpns = [rng.getrandbits(20) for _ in range(10)] + [(rng.getrandbits(10) << 10) for _ in range(4)]
asids = [0, 1, 2, 3, 511]
lines = []; hits = 0; looks = 0
for _ in range(n_ops):
    op = rng.choices([0, 1, 2, 3], [50, 30, 8, 4])[0]
    vpn = rng.choice(vpns) ^ (rng.getrandbits(10) if rng.random() < 0.4 else 0)
    asid = rng.choice(asids); ppn = rng.getrandbits(22); sup = int(rng.random() < 0.25)
    flags = rng.getrandbits(8) | 1; idx = rng.randrange(entries); va_v = rng.getrandbits(1); as_v = rng.getrandbits(1)
    eh = ei = ep = es = ef = 0
    if op == 0:
        looks += 1; r = ref.lookup(vpn, asid)
        if r: hits += 1; eh = 1; ei, ep, es, ef = r[0], r[1], int(r[2]), r[3]
    elif op == 1: ref.fill(vpn, asid, ppn, bool(sup), flags)
    elif op == 2: ref.sfence(va_v, vpn, as_v, asid)
    else: ref.inv(idx)
    lines.append("%x %x %x %x %x %x %x %x %x %x %x %x %x %x" % (op, vpn, asid, ppn, sup, flags, idx, va_v, as_v, eh, ei, ep, es, ef))
open(out, "w").write("\n".join(lines) + "\n")
print(f"vectors seed={seed} entries={entries} ops={n_ops} lookups={looks} hits={hits}")
# SPDX-License-Identifier: Apache-2.0
