#!/usr/bin/env bash
# Work-copy build for Verilator 5.020 (apt). usage: wc_build.sh <ooo_root> <fusion> <isol> <brcmp> <name>
set -euo pipefail
R=$1; F=$2; I=$3; B=$4; N=$5
cd "$R/sim"
# stub TB without SAIF (header absent in 5.020); work copy only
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
verilator --cc ../rtl/alu.sv ../rtl/imm_gen.sv ../rtl/regfile.sv ../rtl/regfile_pipelined.sv ../rtl/decoder.sv ../rtl/muldiv_iter.sv ../rtl/pipeline_regs.sv ../rtl/hazard_unit.sv ../rtl/trap_unit.sv ../rtl/csr_file.sv ../rtl/isol_gate.sv ../rtl/core_top_pipelined.sv --top-module core_top_pipelined -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME -Wno-fatal --public-flat-rw --exe tb_wc.cpp -CFLAGS "-std=c++14" -GFUSION_EN=$F -GISOL_EN=$I -GBR_CMP_EN=$B --Mdir $OBJ -o "$BIN" > $OBJ.vlog 2>&1 || { tail -20 $OBJ.vlog; exit 1; }
CCACHE_DISABLE=1 make -C $OBJ -f Vcore_top_pipelined.mk "$BIN" LINK=g++ > $OBJ.mklog 2>&1 || { tail -20 $OBJ.mklog; exit 1; }
md5sum "$BIN"
