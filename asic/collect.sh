#!/usr/bin/env bash
source ~/asic/env.sh
OR=$HOME/asic/tools/openroad/bin/openroad
F=$HOME/asic/src/OpenROAD-flow-scripts/flow
W=$HOME/asic/rv32_sv32_asic/run
one() {
  local plat=$1 var=$2 libs=$3
  local res=$W/results/$plat/rv32_sv32_asic/$var
  echo "##### $plat/$var"
  ls -l $res/6_final.gds $res/6_final.odb $res/6_final.def 2>&1
  cat > /tmp/m.tcl <<TCL
foreach f [glob $libs] { read_liberty \$f }
read_db $res/5_2_route.odb
read_sdc $res/5_2_route.sdc
source $F/platforms/$plat/setRC.tcl
estimate_parasitics -placement
report_design_area
report_cell_usage
report_clock_skew
TCL
  $OR -exit /tmp/m.tcl 2>&1 | grep -viE 'STA-1171|^\[WARNING' | tail -60
  grep -hiE 'wire ?length|number of vias|total via' $W/logs/$plat/rv32_sv32_asic/$var/5_2_route.log | tail -8
}
one nangate45 base "$F/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib"
one gt2n p600 "$F/platforms/gt2n/lib/*.lib"
