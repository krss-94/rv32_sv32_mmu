#!/usr/bin/env bash
source ~/asic/env.sh
make -C ~/asic/src/OpenROAD-flow-scripts/flow -j1 \
  DESIGN_CONFIG=$HOME/asic/rv32_sv32_asic/config_gt2n.mk \
  WORK_HOME=$HOME/asic/rv32_sv32_asic/run NUM_CORES=4 \
  PYTHON_EXE=$HOME/asic/venv/bin/python3 \
  OPENROAD_EXE=$HOME/asic/tools/openroad/bin/openroad \
  YOSYS_EXE=$HOME/oss-cad-suite/bin/yosys "$@" > /tmp/rv32_gt2n.log 2>&1
echo "EXIT: $?"
