"""Random sparse Sv32 page-table generator (original). Builds tables in a dict of words."""
import random
from .sv32_model import (PTE_V, PTE_R, PTE_W, PTE_X, PTE_U, PTE_G, PTE_A, PTE_D)

KINDS = ["leaf4k", "super", "invalid", "nonleaf_l0", "misaligned_super", "w_no_r"]


class PageTables:
    def __init__(self, root_pa=0x80010000, pool_base=0x80011000, pool_pages=64, seed=0):
        self.mem = {}
        self.root = root_pa
        self.next_pt = pool_base
        self.pool_end = pool_base + pool_pages * 4096
        self.rng = random.Random(seed)
        self.l0_tables = {}                      # vpn1 -> table pa
        self.mapped = []                         # (va_base, kind)

    def _alloc(self):
        assert self.next_pt < self.pool_end, "page-table pool exhausted"
        pa = self.next_pt
        self.next_pt += 4096
        return pa

    def word(self, pa):
        return self.mem.get(pa & ~3, 0)

    def rand_flags(self, force=None):
        r = self.rng
        f = 0
        f |= PTE_R if r.random() < 0.8 else 0
        f |= PTE_W if r.random() < 0.5 else 0
        f |= PTE_X if r.random() < 0.4 else 0
        if not (f & (PTE_R | PTE_X)):
            f |= PTE_R
        if (f & PTE_W) and not (f & PTE_R):
            f |= PTE_R
        f |= PTE_U if r.random() < 0.5 else 0
        f |= PTE_G if r.random() < 0.2 else 0
        f |= PTE_A if r.random() < 0.85 else 0
        f |= PTE_D if r.random() < 0.7 else 0
        return (f | (force or 0)) | PTE_V

    def rand_ppn(self, aligned_super=False):
        r = self.rng.getrandbits(22)
        if aligned_super:
            r &= ~0x3FF
        return r

    def put_l1(self, vpn1, kind):
        pa = self.root + vpn1 * 4
        r = self.rng
        if kind == "super":
            self.mem[pa] = (self.rand_ppn(True) << 10) | self.rand_flags()
        elif kind == "misaligned_super":
            ppn = self.rand_ppn() | (1 + r.randrange(1023))
            self.mem[pa] = (ppn << 10) | self.rand_flags()
        elif kind == "invalid":
            self.mem[pa] = r.getrandbits(32) & ~PTE_V
        elif kind == "w_no_r":
            self.mem[pa] = (self.rand_ppn(True) << 10) | PTE_V | PTE_W | (PTE_A | PTE_D)
        else:                                    # pointer to an L0 table
            t = self.l0_tables.get(vpn1) or self._alloc()
            self.l0_tables[vpn1] = t
            self.mem[pa] = ((t >> 12) << 10) | PTE_V
        self.mapped.append((vpn1 << 22, kind))

    def put_l0(self, vpn1, vpn0, kind):
        if vpn1 not in self.l0_tables:
            self.put_l1(vpn1, "ptr")
        t = self.l0_tables[vpn1]
        pa = t + vpn0 * 4
        if kind == "leaf4k":
            self.mem[pa] = (self.rand_ppn() << 10) | self.rand_flags()
        elif kind == "invalid":
            self.mem[pa] = self.rng.getrandbits(32) & ~PTE_V
        elif kind == "nonleaf_l0":
            self.mem[pa] = (self.rand_ppn() << 10) | PTE_V
        elif kind == "w_no_r":
            self.mem[pa] = (self.rand_ppn() << 10) | PTE_V | PTE_W | (PTE_A | PTE_D)
        else:
            raise ValueError(kind)
        self.mapped.append(((vpn1 << 22) | (vpn0 << 12), kind))

    def populate(self, n_l1=6, n_l0=24):
        r = self.rng
        for _ in range(n_l1):
            self.put_l1(r.randrange(1024), r.choice(["super", "invalid", "misaligned_super", "w_no_r", "ptr"]))
        for _ in range(n_l0):
            v1 = r.randrange(1024)
            self.put_l0(v1, r.randrange(1024), r.choice(["leaf4k"] * 5 + ["invalid", "nonleaf_l0", "w_no_r"]))
        return self

    def random_va(self):
        if self.mapped and self.rng.random() < 0.8:
            base, _ = self.rng.choice(self.mapped)
            return (base | self.rng.getrandbits(12)) & 0xFFFFFFFF if self.rng.random() < 0.5 \
                else (base | (self.rng.getrandbits(10) << 12 if base & 0xFFC00000 == base else 0) | self.rng.getrandbits(12))
        return self.rng.getrandbits(32)
# SPDX-License-Identifier: Apache-2.0
