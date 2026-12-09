"""Generate page tables + translation vectors with expected results from model/sv32_model.py.
mem.txt:  addr data (hex)            vec.txt: va acc eff_s sum mxr | exp_fault exp_cause exp_pa exp_reads
Prints the distribution of outcome reasons so coverage of fault classes is visible."""
import sys, os, collections
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from model.sv32_model import translate, LOAD, STORE, FETCH, PRIV_S, PRIV_U
from model.pt_gen import PageTables
seed, n, outdir = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
os.makedirs(outdir, exist_ok=True)
ROOT = 0x80010000
SATP = (1 << 31) | (ROOT >> 12)
pt = PageTables(root_pa=ROOT, seed=seed).populate(n_l1=10, n_l0=60)
rng = pt.rng
with open(os.path.join(outdir, "mem.txt"), "w") as f:
    for a, d in sorted(pt.mem.items()): f.write("%x %x\n" % (a, d))
dist = collections.Counter()
with open(os.path.join(outdir, "vec.txt"), "w") as f:
    for _ in range(n):
        va = pt.random_va(); acc = rng.choice([LOAD, STORE, FETCH]); s = rng.getrandbits(1)
        sum_, mxr = rng.getrandbits(1), rng.getrandbits(1)
        r = translate(va, acc, PRIV_S if s else PRIV_U, SATP, pt.word, sum_=sum_, mxr=mxr)
        dist["OK-L%d" % r.level if r.ok else r.reason] += 1
        f.write("%x %x %x %x %x %x %x %x %x\n" % (va, acc, s, sum_, mxr, int(not r.ok), r.cause, r.pa if r.ok else 0, r.reads))
print("seed=%d n=%d" % (seed, n), dict(sorted(dist.items())))
# SPDX-License-Identifier: Apache-2.0
