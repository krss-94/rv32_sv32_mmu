import os, sys
from pathlib import Path
from cocotb_tools.runner import get_runner
root = Path(__file__).resolve().parents[2]
r = get_runner("verilator")
r.build(sources=[root / "rtl/mmu/sv32_tlb.sv"], hdl_toplevel="sv32_tlb", always=True,
        parameters={"ENTRIES": int(os.environ.get("TLB_ENTRIES", "4"))},
        build_args=["-Wno-fatal"], build_dir=os.environ.get("BUILD_DIR", "/tmp/cc_tlb"))
r.test(hdl_toplevel="sv32_tlb", test_module="test_tlb_random", test_dir=str(Path(__file__).parent),
       build_dir=os.environ.get("BUILD_DIR", "/tmp/cc_tlb"))
# SPDX-License-Identifier: Apache-2.0
