import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", ".."))
from model.sv32_model import perm_check, PTE_A, PTE_D, STORE, PRIV_S, PRIV_U
out = []
for idx in range(1 << 13):
    flags = idx & 0xFF
    acc = (idx >> 8) & 3
    eff_s = (idx >> 10) & 1
    sum_ = (idx >> 11) & 1
    mxr = (idx >> 12) & 1
    if acc == 3:
        out.append("0"); continue
    priv = PRIV_S if eff_s else PRIV_U
    ok, _ = perm_check(flags, acc, priv, sum_, mxr)
    ok_ad, _ = perm_check(flags | PTE_A | PTE_D, acc, priv, sum_, mxr)
    out.append("%x" % ((1 if ok else 0) | ((1 if (not ok and ok_ad) else 0) << 1)))
open(sys.argv[1], "w").write("\n".join(out) + "\n")
# SPDX-License-Identifier: Apache-2.0
