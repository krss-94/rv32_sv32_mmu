"""Python reference TLB (same policy as sv32_tlb: first invalid, else round-robin)."""
class RefTLB:
    def __init__(self, n):
        self.n = n
        self.e = [None] * n
        self.rr = 0

    def _vm(self, e, vpn):
        return (e["vpn"] >> 10) == (vpn >> 10) if e["sup"] else e["vpn"] == vpn

    def lookup(self, vpn, asid):
        for i, e in enumerate(self.e):
            if e and (e["g"] or e["asid"] == asid) and self._vm(e, vpn):
                ppn = ((e["ppn"] >> 10) << 10) | (vpn & 0x3FF) if e["sup"] else e["ppn"]
                return i, ppn, e["sup"], e["flags"]
        return None

    def fill(self, vpn, asid, ppn, sup, flags):
        g = (flags >> 5) & 1
        for i, e in enumerate(self.e):
            if e and e["sup"] == sup and e["g"] == g and (g or e["asid"] == asid) and self._vm(e, vpn):
                tgt = i; break
        else:
            free = [i for i, e in enumerate(self.e) if e is None]
            if free:
                tgt = free[0]
            else:
                tgt = self.rr; self.rr = (self.rr + 1) % self.n
        self.e[tgt] = dict(vpn=vpn, asid=asid, ppn=ppn, sup=sup, g=g, flags=flags)

    def inv(self, idx):
        self.e[idx] = None

    def sfence(self, va_v, vpn, as_v, asid):
        for i, e in enumerate(self.e):
            if not e: continue
            va_m = self._vm(e, vpn); as_m = (not e["g"]) and e["asid"] == asid
            kill = True if (not va_v and not as_v) else va_m if (va_v and not as_v) else as_m if (as_v and not va_v) else (va_m and as_m)
            if kill: self.e[i] = None


# SPDX-License-Identifier: Apache-2.0
