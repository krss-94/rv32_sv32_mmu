#!/usr/bin/env bash
i=$1; R=/home/claude/rv32_final; P=$R/verif/mcy/tlb; W=/tmp/tt/$i; rm -rf $W; mkdir -p $W; cd $W
python3 -I - $i $P <<'PY'
import sqlite3,sys
d=sqlite3.connect(sys.argv[2]+'/database/db.sqlite3'); open('input.txt','w').write(f"{sys.argv[1]} {d.execute('select mutation from mutations where mutation_id=?',(int(sys.argv[1]),)).fetchone()[0]}\n")
PY
SCRIPTS=/usr/local/share/mcy/scripts bash /usr/local/share/mcy/scripts/create_mutated.sh -d $P/database/design.il >/dev/null 2>&1
sed -i 's/^module sv32_tlb(/module sv32_tlb #(parameter ENTRIES = 4) (/' mutated.v
MMU="$R/rtl/pkg/sv32_pkg.sv $R/rtl/mmu/sv32_perm.sv $W/mutated.v $R/rtl/mmu/sv32_ptw.sv $R/rtl/mmu/sv32_ptw_arb.sv $R/rtl/mmu/sv32_mmu_top.sv"
for t in d4 flags; do mkdir $t; (cd $t && verilator --binary --timing -Wno-fatal --top-module tb_mmu_$t $MMU $R/tb/mmu/tb_mmu_$t.sv >b.log 2>&1 && ./obj_dir/Vtb_mmu_$t | grep -E "FAIL|MMU_" | head -3 | sed "s/^/[$i $t] /"); done
for CFG in "0 3 40 0 1" "0 3 40 0 2" "1 3 40 20 1" "1 1 100000 0 2"; do set -- $CFG; n=t$1$2$3k$4_$5; mkdir $n
 (cd $n && verilator --binary --timing -Wno-fatal --top-module tb_mmu_top -GARB_MODE=$1 -GLATMAX=$2 -GSFENCE_EVERY=$3 -GKILL_EVERY=$4 $MMU $R/tb/mmu/tb_mmu_top.sv >b.log 2>&1 && python3 $R/tb/mmu/gen_mmu_vectors.py $5 3000 . >/dev/null && ./obj_dir/Vtb_mmu_top | grep MMU_TOP | head -1 | cut -c1-40,150-230 | sed "s/^/[$i $n] /"); done
