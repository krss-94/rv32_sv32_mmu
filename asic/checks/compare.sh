#!/usr/bin/env bash
set -eo pipefail
source "$HOME/asic/env.sh"
set -u
binary=$(realpath -- "${1:?provide the demand-paging demo.bin}")
cd -- "$(dirname -- "$0")/.."
mkdir -p "run/compare_f${FUSION:-0}"
cd "run/compare_f${FUSION:-0}"
verilator --version > versions.txt
python3 ../../checks/compare.py "$binary"
mapfile -t rtl < <(sed 's|^|../../|' ../../sources.f)
# Both RTL variants use the exact same initial memory image in this check.
verilator --binary --timing -j 2 -Wno-fatal -UVERILATOR --top-module compare \
    "${rtl[@]}" ../../rtl/rv32_sv32_asic.sv compare.sv > build.log 2>&1
./obj_dir/Vcompare | tee compare.log
grep -q '^PASS demo_demand_paging' compare.log
grep -q '^COMPARE PASS:' compare.log
