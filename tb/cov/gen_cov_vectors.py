"""Coverage-oriented vector generator: like tb/mmu/gen_mmu_vectors.py but the page-table mix is rich in superpages,
a hot set mixes super and 4K pages, so super fills/hits, global entries and replacement all occur. Static tables."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from model.sv32_model import translate, LOAD, STORE, FETCH, PRIV_S, PRIV_U
from model.pt_gen import PageTables
seed, n, outdir = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
ROOT = int(sys.argv[4], 16) << 12 if len(sys.argv) > 4 else 0x80010000   # arg 4: root PPN (hex)
os.makedirs(outdir, exist_ok=True)
SATP = (1 << 31) | (ROOT >> 12)
pt = PageTables(root_pa=ROOT, pool_base=ROOT + 0x1000, seed=seed, pool_pages=96)
rng = pt.rng
for _ in range(36):
    pt.put_l1(rng.randrange(1024), rng.choice(["super"] * 8 + ["misaligned_super", "invalid", "w_no_r", "ptr"]))
for _ in range(48):
    pt.put_l0(rng.randrange(1024), rng.randrange(1024), rng.choice(["leaf4k"] * 6 + ["invalid", "nonleaf_l0", "w_no_r"]))
with open(os.path.join(outdir, "mem.txt"), "w") as f:
    for a, d in sorted(pt.mem.items()): f.write("%x %x\n" % (a, d))
leaves = [(b, k) for b, k in pt.mapped if k in ("leaf4k", "super")]
sup = [(b, k) for b, k in leaves if k == "super"]; k4 = [(b, k) for b, k in leaves if k == "leaf4k"]
def leaf_va(pool):
    b, k = rng.choice(pool)
    return (b | (rng.getrandbits(10) << 12 if k == "super" else 0) | rng.getrandbits(12)) & 0xFFFFFFFF
hot = [leaf_va(sup) for _ in range(10)] + [leaf_va(k4) for _ in range(14)]
def pick_ok(va):
    for _ in range(12):
        acc = rng.choice([LOAD, STORE, FETCH]); s = rng.getrandbits(1); sm, mx = rng.getrandbits(1), rng.getrandbits(1)
        r = translate(va, acc, PRIV_S if s else PRIV_U, SATP, pt.word, sum_=sm, mxr=mx)
        if r.ok: return acc, s, sm, mx
    return None
cnt = {"i": [0, 0], "d": [0, 0]}
with open(os.path.join(outdir, "ivec.txt"), "w") as fi, open(os.path.join(outdir, "dvec.txt"), "w") as fd:
    for _ in range(n):
        va = (rng.choice(hot) & ~0xFFF | rng.getrandbits(12)) if rng.random() < 0.85 else pt.random_va()
        if rng.random() < 0.15: va = leaf_va(sup if rng.random() < 0.5 else k4)   # cold leaf: forces replacement
        pk = pick_ok(va) if rng.random() < 0.75 else None
        acc, s, sum_, mxr = pk if pk else (rng.choice([LOAD, STORE, FETCH]), rng.getrandbits(1), rng.getrandbits(1), rng.getrandbits(1))
        if acc == FETCH: sum_ = mxr = 0
        r = translate(va, acc, PRIV_S if s else PRIV_U, SATP, pt.word, sum_=sum_, mxr=mxr)
        line = "%x %x %x %x %x %x %x %x %x\n" % (va, acc, s, sum_, mxr, int(not r.ok), r.cause, r.pa if r.ok else 0, r.reads)
        side = "i" if acc == FETCH else "d"
        cnt[side][int(not r.ok)] += 1
        (fi if side == "i" else fd).write(line)
print("seed=%d ok/fault  I=%s  D=%s  supers=%d leaf4k=%d" % (seed, cnt["i"], cnt["d"], len(sup), len(k4)))
# SPDX-License-Identifier: Apache-2.0
