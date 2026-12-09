#!/usr/bin/env bash
# B13b: build one sweep sim for (I_ENTRIES, D_ENTRIES). FUSION_EN=0 ISOL_EN=0 BR_CMP_EN=0 (D3: FUSION_EN=0 for paging work).
# usage: REPO=<rv32_sv32_mmu root> build_point.sh <patched core copy (b8b,b9a,b9b,b9c applied)> <I> <D> <outdir>
# Never edits the core copy or the repo: works on a fresh copy under <outdir>/core. Re-run to resume an interrupted make.
set -euo pipefail
SRC=$1; I=$2; D=$3; OUT=$4; REPO=${REPO:?set REPO}
W=$OUT/core_i${I}_d${D}; BIN=$OUT/sim_i${I}_d${D}
mkdir -p $OUT
if [ ! -d $W ]; then cp -r $SRC $W; fi
cd $W/sim
if [ ! -f tb_sweep.cpp ]; then
python3 - <<'PY'
import re
s=open('tb_pipeline.cpp').read()
s=s.replace('#include "verilated_saif_c.h"','')
s=re.sub(r'std::unique_ptr<VerilatedSaifC> tfp;.*?tfp->open\(saif_path\);\n    }\n','struct NoTfp{void dump(uint64_t){} void close(){} explicit operator bool()const{return false;}} ; NoTfp* tfp=nullptr; (void)getenv;\n',s,flags=re.S)
s=s.replace('if (tfp && cyc','if (false && cyc')
hook='''        if (top->dbg_mem_we && top->dbg_mem_addr == 0x80000000u && ((top->dbg_mem_wdata & 0xff) == 'S' || (top->dbg_mem_wdata & 0xff) == 'E'))
            fprintf(stderr, "\\nSWEEP %c cyc=%ld ih=%u im=%u dh=%u dm=%u pr=%u\\n", (char)(top->dbg_mem_wdata & 0xff), cyc, top->dbg_itlb_hit_cnt, top->dbg_itlb_miss_cnt, top->dbg_dtlb_hit_cnt, top->dbg_dtlb_miss_cnt, top->dbg_ptw_rd_cnt);
        if (top->dbg_mem_we && top->dbg_mem_addr == 0x80000008u) { fprintf(stderr, "\\nSWEEP SUM=0x%08x\\n", top->dbg_mem_wdata); break; }
'''
key='        if (tb_trace) {\n            uint32_t mar'
assert s.count(key)==1
s=s.replace(key,hook+key)
open('tb_sweep.cpp','w').write(s)
PY
fi
sed -i '/UNOPTPUBLIC/d' ../rtl/core_top_pipelined.sv
sed -i "s/sv32_mmu_top #(.I_ENTRIES([0-9]*), .D_ENTRIES([0-9]*), .ARB_MODE(0)) u_mmu/sv32_mmu_top #(.I_ENTRIES($I), .D_ENTRIES($D), .ARB_MODE(0)) u_mmu/" ../rtl/core_top_pipelined.sv
grep -q "I_ENTRIES($I), .D_ENTRIES($D)" ../rtl/core_top_pipelined.sv || { echo "entries sed failed"; exit 1; }
OBJ=obj_sw
MMU="$REPO/rtl/pkg/sv32_pkg.sv $REPO/rtl/mmu/sv32_perm.sv $REPO/rtl/mmu/sv32_tlb.sv $REPO/rtl/mmu/sv32_ptw.sv $REPO/rtl/mmu/sv32_ptw_arb.sv $REPO/rtl/mmu/sv32_mmu_top.sv"
if [ ! -f $OBJ/Vcore_top_pipelined.mk ]; then
verilator --cc $MMU ../rtl/alu.sv ../rtl/imm_gen.sv ../rtl/regfile.sv ../rtl/regfile_pipelined.sv ../rtl/decoder.sv ../rtl/muldiv_iter.sv ../rtl/pipeline_regs.sv ../rtl/hazard_unit.sv ../rtl/trap_unit.sv ../rtl/csr_file.sv ../rtl/isol_gate.sv ../rtl/core_top_pipelined.sv --top-module core_top_pipelined -Wno-fatal -Wno-UNOPTFLAT --public-flat-rw --exe tb_sweep.cpp -CFLAGS "-std=c++14 -O1" -GFUSION_EN=0 -GISOL_EN=0 -GBR_CMP_EN=0 --Mdir $OBJ -o "$BIN" > $OBJ.vlog 2>&1 || { tail -20 $OBJ.vlog; exit 1; }
fi
CCACHE_DISABLE=1 make -C $OBJ -f Vcore_top_pipelined.mk "$BIN" LINK=g++ > $OBJ.mklog 2>&1 || { tail -5 $OBJ.mklog; echo "make incomplete (rerun to resume)"; exit 2; }
md5sum "$BIN"
# SPDX-License-Identifier: Apache-2.0
