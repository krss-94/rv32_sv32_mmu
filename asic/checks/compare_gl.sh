#!/usr/bin/env bash
set -eo pipefail
source "$HOME/asic/env.sh"
set -u
binary=$(realpath -- "${1:?demo.bin}")
net=$(realpath -- "${2:?netlist 6_final.v}")
lib=$(realpath -- "${3:?liberty .lib}")
cd -- "$(dirname -- "$0")/.."
mkdir -p run/compare_gl
cd run/compare_gl
verilator --version > versions.txt
python3 ../../checks/compare.py "$binary"
python3 ../../checks/lib2v.py "$lib" "$net" cells.v
python3 - <<'PY'
import re
s = open('compare.sv').read()
n = re.sub(r'(rv32_sv32_asic)\s*#\(.*?\)\s*(\w+)\s*\(', r'\1 \2 (', s, flags=re.S)
print('dut parameter list stripped' if n != s else 'no dut parameter list found')
open('compare.sv', 'w').write(n)
PY
mapfile -t rtl < <(sed 's|^|../../|' ../../sources.f)
verilator --binary --timing -j 2 -Wno-fatal -UVERILATOR --top-module compare \
    "${rtl[@]}" "$net" cells.v compare.sv > build.log 2>&1
./obj_dir/Vcompare | tee compare.log
grep -q '^PASS demo_demand_paging' compare.log
grep -q '^COMPARE PASS:' compare.log
