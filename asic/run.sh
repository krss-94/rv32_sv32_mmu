#!/usr/bin/env bash
set -eo pipefail
source "$HOME/asic/env.sh"
set -u
root=$(cd -- "$(dirname -- "$0")" && pwd)
flow="$HOME/asic/src/OpenROAD-flow-scripts/flow"
yosys="$HOME/oss-cad-suite/bin/yosys"
openroad="$HOME/asic/tools/openroad/bin/openroad"
python="$HOME/asic/venv/bin/python3"
cd "$root"
mkdir -p run
exec 9>run/flow.lock
flock -n 9 || { echo 'An ASIC flow run is already active.' >&2; exit 1; }
{
    uname -m
    "$yosys" -V
    "$openroad" -version
    klayout -v
    "$python" --version
} > run/versions.txt
sha256sum --check sources.sha256
if [[ ${1:-} == elaborate ]]; then
    cd rtl/core
    files=$(sed 's|^|../../|' ../../sources.f | paste -sd ' ' -)
    "$yosys" -m slang -p "read_slang --top core_top_pipelined -G FUSION_EN=0 -G ISOL_EN=0 -G BR_CMP_EN=0 $files; hierarchy -check -top core_top_pipelined; proc; memory_collect; stat; write_rtlil ../../run/original.il" 2>&1 | tee ../../run/elaboration.log
    exit
fi
"$python" prepare.py
# Avoid changing the user's ORFS install or colliding with the GCD reference.
if [[ $# == 0 ]]; then set -- all; fi
make -C "$flow" -j1 DESIGN_CONFIG="$root/config.mk" WORK_HOME="$root/run" \
    NUM_CORES=4 PYTHON_EXE="$python" OPENROAD_EXE="$openroad" \
    YOSYS_EXE="$yosys" "$@" 2>&1 | tee -a run/flow.log
