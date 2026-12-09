"""Sv32 golden model (original implementation, written from the privileged spec).

Memory is a callable/dict of 32-bit words keyed by physical address (word aligned).
translate() returns a Result with either a physical address or a page-fault cause.
Svade: A=0, or D=0 on store -> page fault (software updates the bits).
"""
from dataclasses import dataclass
from typing import Callable, Optional

PAGE = 12
LOAD, STORE, FETCH = 0, 1, 2
PRIV_U, PRIV_S, PRIV_M = 0, 1, 3
CAUSE = {FETCH: 12, LOAD: 13, STORE: 15}

PTE_V, PTE_R, PTE_W, PTE_X, PTE_U, PTE_G, PTE_A, PTE_D = (1 << i for i in range(8))


@dataclass(frozen=True)
class Result:
    ok: bool
    pa: int = 0
    cause: int = 0          # valid when not ok
    level: int = -1         # level of the leaf (1 = 4 MiB superpage, 0 = 4 KiB)
    reads: int = 0          # PTE reads performed
    reason: str = ""        # fault classification (for coverage/triage)
    pte: int = 0            # leaf PTE (when ok)


def satp_fields(satp: int):
    return (satp >> 31) & 1, (satp >> 22) & 0x1FF, satp & 0x3FFFFF


def perm_check(pte: int, acc: int, priv: int, sum_: int, mxr: int):
    """Return (ok, reason) for a leaf PTE and an effective privilege (U or S)."""
    r, w, x = bool(pte & PTE_R), bool(pte & PTE_W), bool(pte & PTE_X)
    u = bool(pte & PTE_U)
    if priv == PRIV_U and not u:
        return False, "U-access-to-S-page"
    if priv == PRIV_S and u:
        if acc == FETCH:
            return False, "S-fetch-from-U-page"
        if not sum_:
            return False, "S-access-to-U-page-no-SUM"
    if acc == FETCH:
        if not x:
            return False, "no-X"
    elif acc == LOAD:
        if not (r or (mxr and x)):
            return False, "no-R"
    else:
        if not w:
            return False, "no-W"
    if not (pte & PTE_A):
        return False, "A=0"
    if acc == STORE and not (pte & PTE_D):
        return False, "D=0-store"
    return True, ""


def effective_priv(priv: int, acc: int, mprv: int, mpp: int) -> int:
    if acc != FETCH and priv == PRIV_M and mprv:
        return mpp
    return priv


def translate(va: int, acc: int, priv: int, satp: int, read_word: Callable[[int], int],
              sum_: int = 0, mxr: int = 0, mprv: int = 0, mpp: int = 0,
              pa_w: int = 32) -> Result:
    """Translate one access. priv is the *current* privilege; MPRV/MPP are applied here."""
    eff = effective_priv(priv, acc, mprv, mpp)
    mode, _asid, ppn = satp_fields(satp)
    if eff == PRIV_M or mode == 0:
        return Result(True, va & 0xFFFFFFFF, reads=0, reason="bare")
    cause = CAUSE[acc]
    vpn = [(va >> 12) & 0x3FF, (va >> 22) & 0x3FF]
    a = ppn << PAGE
    reads = 0
    for level in (1, 0):
        pte = read_word((a + vpn[level] * 4) & ((1 << pa_w) - 1)) & 0xFFFFFFFF
        reads += 1
        if not (pte & PTE_V):
            return Result(False, cause=cause, reads=reads, reason=f"invalid-L{level}")
        if (pte & PTE_W) and not (pte & PTE_R):
            return Result(False, cause=cause, reads=reads, reason="reserved-W-no-R")
        if pte & (PTE_R | PTE_X):                      # leaf
            if level == 1 and ((pte >> 10) & 0x3FF) != 0:
                return Result(False, cause=cause, level=1, reads=reads, reason="misaligned-super")
            ok, why = perm_check(pte, acc, eff, sum_, mxr)
            if not ok:
                return Result(False, cause=cause, level=level, reads=reads, reason=why)
            ppn_full = (pte >> 10) & 0x3FFFFF
            if level == 1:
                pa = ((ppn_full >> 10) << 22) | (vpn[0] << 12) | (va & 0xFFF)
            else:
                pa = (ppn_full << 12) | (va & 0xFFF)
            return Result(True, pa & ((1 << pa_w) - 1), level=level, reads=reads, pte=pte)
        if pte & (PTE_U | PTE_A | PTE_D):                # pointer PTE with U/A/D set: reserved (Finding 1, matches Spike)
            return Result(False, cause=cause, level=level, reads=reads, reason="nonleaf-uad")
        if level == 0:                                   # pointer at level 0
            return Result(False, cause=cause, level=0, reads=reads, reason="nonleaf-at-L0")
        a = ((pte >> 10) & 0x3FFFFF) << PAGE
    raise AssertionError("unreachable")
# SPDX-License-Identifier: Apache-2.0
