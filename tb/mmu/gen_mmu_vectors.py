"""Page tables + per-side translation vectors for tb_mmu_top. Same line format as the PTW vectors;
ivec.txt holds fetches, dvec.txt holds loads/stores. Static tables => results are interleaving-independent."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from model.sv32_model import translate, LOAD, STORE, FETCH, PRIV_S, PRIV_U
from model.pt_gen import PageTables
seed, n, outdir = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
os.makedirs(outdir, exist_ok=True)
ROOT = 0x80010000; SATP = (1 << 31) | (ROOT >> 12)
pt = PageTables(root_pa=ROOT, seed=seed).populate(n_l1=8, n_l0=40)
rng = pt.rng
with open(os.path.join(outdir, "mem.txt"), "w") as f:
    for a, d in sorted(pt.mem.items()): f.write("%x %x\n" % (a, d))
# hot set built from mapped leaves so most translations can succeed and TLBs actually hit
leaves = [(b, k) for b, k in pt.mapped if k in ("leaf4k", "super")]
def leaf_va():
    b, k = rng.choice(leaves)
    return (b | (rng.getrandbits(10) << 12 if k == "super" else 0) | rng.getrandbits(12)) & 0xFFFFFFFF
hot = [leaf_va() for _ in range(24)]
def pick_ok(va):
    for _ in range(12):
        acc = rng.choice([LOAD, STORE, FETCH]); s = rng.getrandbits(1); sm, mx = rng.getrandbits(1), rng.getrandbits(1)
        r = translate(va, acc, PRIV_S if s else PRIV_U, SATP, pt.word, sum_=sm, mxr=mx)
        if r.ok: return acc, s, sm, mx
    return None
cnt = {"i": [0, 0], "d": [0, 0]}
with open(os.path.join(outdir, "ivec.txt"), "w") as fi, open(os.path.join(outdir, "dvec.txt"), "w") as fd:
    for _ in range(n):
        va = (rng.choice(hot) & ~0xFFF | rng.getrandbits(12)) if rng.random() < 0.9 else pt.random_va()
        pk = pick_ok(va) if rng.random() < 0.75 else None
        acc, s, sum_, mxr = pk if pk else (rng.choice([LOAD, STORE, FETCH]), rng.getrandbits(1), rng.getrandbits(1), rng.getrandbits(1))
        if acc == FETCH: sum_ = mxr = 0
        r = translate(va, acc, PRIV_S if s else PRIV_U, SATP, pt.word, sum_=sum_, mxr=mxr)
        line = "%x %x %x %x %x %x %x %x %x\n" % (va, acc, s, sum_, mxr, int(not r.ok), r.cause, r.pa if r.ok else 0, r.reads)
        side = "i" if acc == FETCH else "d"
        cnt[side][int(not r.ok)] += 1
        (fi if side == "i" else fd).write(line)
print("seed=%d ok/fault  I=%s  D=%s" % (seed, cnt["i"], cnt["d"]))
# SPDX-License-Identifier: Apache-2.0
