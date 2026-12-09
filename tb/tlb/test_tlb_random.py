"""cocotb random test: sv32_tlb vs a Python reference TLB (same replacement policy). Seeded."""
import os, random
from ref_tlb import RefTLB
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer

N = int(os.environ.get("TLB_ENTRIES", "4"))
OPS = int(os.environ.get("TLB_OPS", "10000"))
SEED = int(os.environ.get("TLB_SEED", "1"))


def drive_idle(d):
    for s in ("fill_v", "inv_v", "sf_v", "sf_va_v", "sf_asid_v"):
        getattr(d, s).value = 0


@cocotb.test()
async def random_vs_reference(dut):
    rng = random.Random(SEED)
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    drive_idle(dut)
    for s in ("lk_vpn", "lk_asid", "fill_vpn", "fill_asid", "fill_ppn", "fill_super", "fill_flags", "inv_idx", "sf_vpn", "sf_asid"):
        getattr(dut, s).value = 0
    for _ in range(3): await RisingEdge(dut.clk)
    dut.rst_n.value = 1
    await RisingEdge(dut.clk)
    ref = RefTLB(N)
    vpns = [rng.getrandbits(20) for _ in range(10)] + [(rng.getrandbits(10) << 10) for _ in range(4)]
    asids = [0, 1, 2, 3, 511]
    mism = lookups = hits = 0
    for step in range(OPS):
        op = rng.choices(["look", "fill", "sf", "inv"], [50, 30, 8, 4])[0]
        vpn = rng.choice(vpns) ^ (rng.getrandbits(10) if rng.random() < 0.4 else 0)
        asid = rng.choice(asids)
        if op == "look":
            dut.lk_vpn.value = vpn; dut.lk_asid.value = asid
            await Timer(1, unit="ns")
            r = ref.lookup(vpn, asid); lookups += 1
            if r is None:
                if int(dut.hit.value) != 0: mism += 1; dut._log.error(f"step {step}: DUT hit, ref miss")
            else:
                hits += 1
                ok = (int(dut.hit.value) == 1 and int(dut.hit_idx.value) == r[0] and int(dut.hit_ppn.value) == r[1]
                      and int(dut.hit_super.value) == int(r[2]) and int(dut.hit_flags.value) == r[3])
                if not ok: mism += 1; dut._log.error(f"step {step}: lookup mismatch ref={r}")
        else:
            drive_idle(dut)
            if op == "fill":
                sup = rng.random() < 0.25
                flags = rng.getrandbits(8) | 1
                ppn = rng.getrandbits(22)
                dut.fill_v.value = 1; dut.fill_vpn.value = vpn; dut.fill_asid.value = asid
                dut.fill_ppn.value = ppn; dut.fill_super.value = int(sup); dut.fill_flags.value = flags
                ref.fill(vpn, asid, ppn, sup, flags)
            elif op == "sf":
                va_v, as_v = rng.getrandbits(1), rng.getrandbits(1)
                dut.sf_v.value = 1; dut.sf_va_v.value = va_v; dut.sf_vpn.value = vpn
                dut.sf_asid_v.value = as_v; dut.sf_asid.value = asid
                ref.sfence(va_v, vpn, as_v, asid)
            else:
                idx = rng.randrange(N)
                dut.inv_v.value = 1; dut.inv_idx.value = idx
                ref.inv(idx)
            await RisingEdge(dut.clk)
            await Timer(1, unit="ns")
            drive_idle(dut)
    dut._log.info(f"TLB_RANDOM seed={SEED} entries={N} ops={OPS} lookups={lookups} hits={hits} mismatches={mism}")
    assert mism == 0
# SPDX-License-Identifier: Apache-2.0
