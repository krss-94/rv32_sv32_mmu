#!/usr/bin/env bash
cd ~/asic/rv32_sv32_asic
O=audit; mkdir -p $O
ORIG=$HOME/asic/projects/rv32_final/rv32_final
FILES=$(cat sources.f | grep -v core_top_pipelined | sed 's|^|rtl_|' >/dev/null; sed 's|^|./|' sources.f)

echo "### A5 parameters / ifdefs" > $O/audit.txt
grep -nE '^\s*(parameter|localparam)|`(ifdef|ifndef|define)' $FILES rtl/rv32_sv32_asic.sv 2>/dev/null | grep -v localparam | head -80 >> $O/audit.txt

echo "### A7 FPGA/vendor constructs" >> $O/audit.txt
grep -nEi 'ram_style|rom_style|\(\*|xilinx|vivado|altera|intel|BUFG|IBUF|\$readmem|initial\b|synthesis translate|keep_hierarchy|dont_touch' $FILES rtl/rv32_sv32_asic.sv 2>/dev/null | head -60 >> $O/audit.txt

echo "### A8 constructs that stress synthesis" >> $O/audit.txt
grep -nE 'always_latch|\bforce\b|\bdisable\b|#[0-9]+|\$display|\$fatal|\$error|assert property|\bcover\b|\bunique\b|\bpriority\b|\bfork\b|\bwait\b' $FILES 2>/dev/null | grep -v '^\s*//' | head -60 >> $O/audit.txt

echo "### sources" >> $O/audit.txt; wc -l $FILES | tail -1 >> $O/audit.txt; wc -l < sources.f >> $O/audit.txt

# source-modification record
for d in core_b11c; do
  diff -ru $ORIG/$d/rtl rtl/core > $O/diff_core_vs_original.patch 2>&1
done
diff -ru $ORIG/rv32_sv32_mmu/rtl/mmu rtl/mmu > $O/diff_mmu_vs_original.patch 2>&1
wc -l $O/*.patch >> $O/audit.txt

# per-stage area/timing from logs
echo "### per-stage" > $O/stages.txt
for v in nangate45/p2 gt2n/p600; do
  p=${v%/*}; var=${v#*/}; L=run/logs/$p/rv32_sv32_asic/$var
  echo "## $v" >> $O/stages.txt
  for f in 2_1_floorplan 3_3_place_gp 3_5_place_dp 4_1_cts 5_2_route 6_report; do
    echo "-- $f" >> $O/stages.txt
    grep -hE 'Design area|^(tns|wns)|worst slack|setup.*slack|Number of instances|Total instances area' $L/$f.log 2>/dev/null | tail -3 >> $O/stages.txt
  done
done
echo "## nangate45 p2 congestion" >> $O/stages.txt
grep -hiE 'overflow|congestion|Total wire length:' run/logs/nangate45/rv32_sv32_asic/p2/5_1_grt.log | tail -8 >> $O/stages.txt
ls run/reports/nangate45/rv32_sv32_asic/p2/ >> $O/stages.txt
echo done
