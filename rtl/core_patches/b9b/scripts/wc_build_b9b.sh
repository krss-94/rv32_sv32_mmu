#!/usr/bin/env bash
# Work-copy build for Verilator 5.020 (apt) with the MMU linked in. NOT RUN in the session that wrote it.
# usage: REPO=<rv32_sv32_mmu root> wc_build_b9a.sh <ooo_root> <fusion> <isol> <brcmp> <name>
# <ooo_root> = a COPY of the core @30fa157 with b8b_core.patch then b9a_over_b8b.patch applied.
# FUSION must be 0 for paging work (D3). Same SAIF/UNOPTPUBLIC work-copy edits as wc_build.sh.
set -euo pipefail
R=$1; F=$2; I=$3; B=$4; N=$5; REPO=${REPO:?set REPO to the rv32_sv32_mmu root}
cd "$R/sim"
python3 - <<'PY'
import re
s=open('tb_pipeline.cpp').read()
s=s.replace('#include "verilated_saif_c.h"','')
s=re.sub(r'std::unique_ptr<VerilatedSaifC> tfp;.*?tfp->open\(saif_path\);\n    }\n','struct NoTfp{void dump(uint64_t){} void close(){} explicit operator bool()const{return false;}} ; NoTfp* tfp=nullptr; (void)getenv;\n',s,flags=re.S)
s=s.replace('if (tfp && cyc','if (false && cyc')
open('tb_wc.cpp','w').write(s)
PY
sed -i '/UNOPTPUBLIC/d' ../rtl/core_top_pipelined.sv
OBJ=obj_wc_$N; BIN="$R/$N"
rm -rf $OBJ "$BIN"
MMU="$REPO/rtl/pkg/sv32_pkg.sv $REPO/rtl/mmu/sv32_perm.sv $REPO/rtl/mmu/sv32_tlb.sv $REPO/rtl/mmu/sv32_ptw.sv $REPO/rtl/mmu/sv32_ptw_arb.sv $REPO/rtl/mmu/sv32_mmu_top.sv"
verilator --cc $MMU ../rtl/alu.sv ../rtl/imm_gen.sv ../rtl/regfile.sv ../rtl/regfile_pipelined.sv ../rtl/decoder.sv ../rtl/muldiv_iter.sv ../rtl/pipeline_regs.sv ../rtl/hazard_unit.sv ../rtl/trap_unit.sv ../rtl/csr_file.sv ../rtl/isol_gate.sv ../rtl/core_top_pipelined.sv --top-module core_top_pipelined -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME -Wno-fatal --public-flat-rw $VEXTRA --exe tb_wc.cpp -CFLAGS "-std=c++14" -GFUSION_EN=$F -GISOL_EN=$I -GBR_CMP_EN=$B --Mdir $OBJ -o "$BIN" > $OBJ.vlog 2>&1 || { tail -20 $OBJ.vlog; exit 1; }
CCACHE_DISABLE=1 make -C $OBJ -f Vcore_top_pipelined.mk "$BIN" LINK=g++ > $OBJ.mklog 2>&1 || { tail -20 $OBJ.mklog; exit 1; }
md5sum "$BIN"
echo "warnings:"; grep -c '%Warning' $OBJ.vlog || true   # list them: grep '%Warning' $OBJ.vlog (UNOPTFLAT here = a combinational loop through stall_exmem/pc_redirect, see D7)
