"""pyvsc functional coverage for sv32_mmu_top, sampled from the trace the monitor in tb_mmu_cov.sv writes.
(cocotb cannot run on Verilator 5.020 here, so sampling is post-run from the monitor trace, not live.)
Usage: mmu_cov.py out_prefix trace1.txt [trace2.txt ...]"""
import sys, vsc

ACC = dict(load=0, store=1, fetch=2)

@vsc.covergroup
class CG_Walk(object):   # walk outcome x access
    def __init__(self):
        self.with_sample(dict(acc=vsc.uint8_t(), outcome=vsc.uint8_t()))
        self.cp_acc = vsc.coverpoint(self.acc, bins=dict(load=vsc.bin(0), store=vsc.bin(1), fetch=vsc.bin(2)))
        # outcome: 0 ok-hit-at-first-lookup, 1 ok-after-walk, 2 fault-page(cause 12/13/15) ; 3 bypass
        self.cp_out = vsc.coverpoint(self.outcome, bins=dict(ok_hit=vsc.bin(0), ok_walk=vsc.bin(1), fault=vsc.bin(2), bypass=vsc.bin(3)))
        self.x = vsc.cross([self.cp_acc, self.cp_out])

@vsc.covergroup
class CG_Cause(object):  # fault cause must match the access type (mismatches are counted separately and must be 0)
    def __init__(self):
        self.with_sample(dict(pair=vsc.uint8_t()))
        self.cp = vsc.coverpoint(self.pair, bins=dict(fetch_12=vsc.bin(2), load_13=vsc.bin(0), store_15=vsc.bin(1)))

@vsc.covergroup
class CG_PermD(object):  # D side: {load,store} x prv x sum x mxr x outcome
    def __init__(self):
        self.with_sample(dict(acc=vsc.uint8_t(), prv=vsc.uint8_t(), sum=vsc.uint8_t(), mxr=vsc.uint8_t(), flt=vsc.uint8_t()))
        self.cp_acc = vsc.coverpoint(self.acc, bins=dict(load=vsc.bin(0), store=vsc.bin(1)))
        self.cp_prv = vsc.coverpoint(self.prv, bins=dict(u=vsc.bin(0), s=vsc.bin(1)))
        self.cp_sum = vsc.coverpoint(self.sum, bins=dict(s0=vsc.bin(0), s1=vsc.bin(1)))
        self.cp_mxr = vsc.coverpoint(self.mxr, bins=dict(m0=vsc.bin(0), m1=vsc.bin(1)))
        self.cp_flt = vsc.coverpoint(self.flt, bins=dict(ok=vsc.bin(0), fault=vsc.bin(1)))
        self.x = vsc.cross([self.cp_acc, self.cp_prv, self.cp_sum, self.cp_mxr, self.cp_flt])

@vsc.covergroup
class CG_PermI(object):  # I side has no SUM/MXR inputs (tied 0 in sv32_mmu_top): fetch x prv x outcome
    def __init__(self):
        self.with_sample(dict(prv=vsc.uint8_t(), flt=vsc.uint8_t()))
        self.cp_prv = vsc.coverpoint(self.prv, bins=dict(u=vsc.bin(0), s=vsc.bin(1)))
        self.cp_flt = vsc.coverpoint(self.flt, bins=dict(ok=vsc.bin(0), fault=vsc.bin(1)))
        self.x = vsc.cross([self.cp_prv, self.cp_flt])

AD_CLASSES = ["load_ok_d0", "load_ok_d1", "load_flt_d0", "load_flt_d1", "store_ok_d1", "store_flt_d0", "store_flt_d1",
              "fetch_ok_d0", "fetch_ok_d1", "fetch_flt_d0", "fetch_flt_d1"]

@vsc.covergroup
class CG_AD(object):     # D bit of the entry that hit at completion x access x outcome. A=0 never sits in the TLB (Svade
    def __init__(self):  # walk faults), checked as a 0-count invariant below; store_ok_d0 is impossible by definition.
        self.with_sample(dict(c=vsc.uint8_t()))
        self.cp = vsc.coverpoint(self.c, bins={n: vsc.bin(i) for i, n in enumerate(AD_CLASSES)})

@vsc.covergroup
class CG_D4(object):     # D4 invalidate+re-walk outcome. I side cannot reach it (needs A=0 entry in TLB).
    def __init__(self):
        self.with_sample(dict(flt=vsc.uint8_t()))
        self.cp = vsc.coverpoint(self.flt, bins=dict(rewalk_ok=vsc.bin(0), rewalk_fault=vsc.bin(1)))

TLB_CLASSES = ["hit_k4_asid", "hit_k4_global", "hit_super_asid", "hit_super_global", "miss_cold", "miss_asid_mismatch"]

@vsc.covergroup
class CG_TLB(object):    # first lookup of each translation, per side
    def __init__(self):
        self.with_sample(dict(side=vsc.uint8_t(), c=vsc.uint8_t()))
        self.cp_side = vsc.coverpoint(self.side, bins=dict(i=vsc.bin(0), d=vsc.bin(1)))
        self.cp_c = vsc.coverpoint(self.c, bins={n: vsc.bin(i) for i, n in enumerate(TLB_CLASSES)})
        self.x = vsc.cross([self.cp_side, self.cp_c])

@vsc.covergroup
class CG_Fill(object):   # fill kinds: super x global x (free slot | replace-when-full | same_tag)
    def __init__(self):
        self.with_sample(dict(side=vsc.uint8_t(), sup=vsc.uint8_t(), gl=vsc.uint8_t(), kind=vsc.uint8_t()))
        self.cp_side = vsc.coverpoint(self.side, bins=dict(i=vsc.bin(0), d=vsc.bin(1)))
        self.cp_sup = vsc.coverpoint(self.sup, bins=dict(k4=vsc.bin(0), super=vsc.bin(1)))
        self.cp_gl = vsc.coverpoint(self.gl, bins=dict(nong=vsc.bin(0), glob=vsc.bin(1)))
        self.cp_kind = vsc.coverpoint(self.kind, bins=dict(free=vsc.bin(0), replace_full=vsc.bin(1), same_tag=vsc.bin(2)))
        self.x = vsc.cross([self.cp_side, self.cp_sup, self.cp_gl, self.cp_kind])

@vsc.covergroup
class CG_Sfence(object): # every sfence form x TLB occupancy, per side
    def __init__(self):
        self.with_sample(dict(side=vsc.uint8_t(), form=vsc.uint8_t(), occ=vsc.uint8_t()))
        self.cp_side = vsc.coverpoint(self.side, bins=dict(i=vsc.bin(0), d=vsc.bin(1)))
        self.cp_form = vsc.coverpoint(self.form, bins=dict(all=vsc.bin(0), asid=vsc.bin(1), va=vsc.bin(2), va_asid=vsc.bin(3)))
        self.cp_occ = vsc.coverpoint(self.occ, bins=dict(empty=vsc.bin(0), partial=vsc.bin(1), full=vsc.bin(2)))
        self.x = vsc.cross([self.cp_side, self.cp_form, self.cp_occ])

@vsc.covergroup
class CG_Asid(object):   # satp.ASID values seen by each side's requests
    def __init__(self):
        self.with_sample(dict(side=vsc.uint8_t(), asid=vsc.uint8_t()))
        self.cp_side = vsc.coverpoint(self.side, bins=dict(i=vsc.bin(0), d=vsc.bin(1)))
        self.cp_asid = vsc.coverpoint(self.asid, bins=dict(a0=vsc.bin(0), a1=vsc.bin(1), a2=vsc.bin(2), a3=vsc.bin(3)))
        self.x = vsc.cross([self.cp_side, self.cp_asid])

ASIDS = [0x000, 0x1FF, 0x155, 0x0AA]   # pool used by tb_mmu_cov (toggles all 9 ASID bits both ways)
EXPECT_CAUSE = {0: 13, 1: 15, 2: 12}
# Bins that are unreachable by construction; reported separately, not counted as holes (justifications in docs/results/b6_coverage.md)
KNOWN_UNREACHABLE = {"CG_Fill": lambda n: n.endswith("same_tag>")}

def main():
    prefix, traces = sys.argv[1], sys.argv[2:]
    g = dict(walk=CG_Walk(), cause=CG_Cause(), permd=CG_PermD(), permi=CG_PermI(), ad=CG_AD(), d4=CG_D4(), tlb=CG_TLB(),
             fill=CG_Fill(), sf=CG_Sfence(), asid=CG_Asid())
    n = dict(O=0, S=0, F=0); inv = dict(cause_mismatch=0, a0_in_tlb=0, store_ok_d0=0, i_side_d4=0, bypass_fault=0)
    for path in traces:
        for ln in open(path):
            t = ln.split(); k = t[0]; v = list(map(int, t[1:])); n[k] += 1
            if k == "O":
                side, acc, s, sm, mx, fhit, fsup, fgl, fmm, flt, cause, dhit, dfl, d4, asid, xen = v
                a = acc if side == 1 else 2
                if not xen:
                    g['walk'].sample(a, 3)
                    if flt: inv['bypass_fault'] += 1
                    continue
                g['walk'].sample(a, 2 if flt else (0 if (fhit and not d4) else 1))
                if flt:
                    g['cause'].sample(a)
                    if cause != EXPECT_CAUSE[a]: inv['cause_mismatch'] += 1
                if side == 1: g['permd'].sample(acc, s, sm, mx, flt)
                else: g['permi'].sample(s, flt)
                if dhit:
                    A = (dfl >> 6) & 1; D = (dfl >> 7) & 1   # flags = {D,A,G,U,X,W,R,V}
                    if not A: inv['a0_in_tlb'] += 1
                    nm = ("store" if a == 1 else "load" if a == 0 else "fetch") + ("_flt" if flt else "_ok") + ("_d1" if D else "_d0")
                    if nm == "store_ok_d0": inv['store_ok_d0'] += 1
                    elif nm in AD_CLASSES: g['ad'].sample(AD_CLASSES.index(nm))
                if d4:
                    if side == 0: inv['i_side_d4'] += 1
                    else: g['d4'].sample(flt)
                if fhit: c = ("hit_super_" if fsup else "hit_k4_") + ("global" if fgl else "asid")
                else: c = "miss_asid_mismatch" if fmm else "miss_cold"
                g['tlb'].sample(side, TLB_CLASSES.index(c))
                if asid in ASIDS: g['asid'].sample(side, ASIDS.index(asid))   # D4 directed TB uses ASID 1 (single value)
            elif k == "S":
                side, va, as_, occ = v; g['sf'].sample(side, {(0, 0): 0, (0, 1): 1, (1, 0): 2, (1, 1): 3}[(va, as_)], occ)
            else:
                side, sup, gl, full, same = v; g['fill'].sample(side, sup, gl, 2 if same else (1 if full else 0))
    rep = vsc.get_coverage_report_model()
    tot_b = tot_h = 0; rows = []; holes = []; known = []
    for cg in rep.covergroups:
        nm = cg.name.split('::')[-1]
        items = list(cg.crosses) if len(cg.crosses) else list(cg.coverpoints)
        for cr in items:
            bins = list(cr.bins)
            nb = len(bins); nh = sum(1 for b in bins if b.count > 0)
            tot_b += nb; tot_h += nh; rows.append((nm, nb, nh))
            for b in bins:
                if b.count == 0:
                    (known if (nm in KNOWN_UNREACHABLE and KNOWN_UNREACHABLE[nm](b.name)) else holes).append((nm, b.name))
    print("TRACE LINES  O=%d S=%d F=%d" % (n['O'], n['S'], n['F']))
    for r in rows: print("%-10s bins %4d  hit %4d  (%.1f%%)" % (r[0], r[1], r[2], 100.0 * r[2] / r[1]))
    print("TOTAL bins %d hit %d (%.1f%%); not hit and argued unreachable: %d; not hit and unexplained: %d" % (tot_b, tot_h, 100.0 * tot_h / tot_b, len(known), len(holes)))
    print("INVARIANTS (must be 0):", inv)
    for h in holes: print("HOLE", h)
    for h in known: print("UNREACHABLE", h)
    vsc.write_coverage_db(prefix + ".xml", fmt="xml")

main()
# SPDX-License-Identifier: Apache-2.0
