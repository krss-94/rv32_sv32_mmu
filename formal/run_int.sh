#!/usr/bin/env bash
# Unbounded proof with abc's interpolation engine (pdr stalls on the TLB comparators, int does not).
# usage: run_int.sh <sbyfile> <task> [timeout_s]    -> prints PROVED_UNBOUNDED or NOT_PROVED (timeout / disproved)
set -u; F=$1; T=$2; TO=${3:-120}; W=$(basename $F .sby)_$T
rm -rf $W; sby -f $F $T >/tmp/sby_$W.log 2>&1
[ -f $W/model/design_aiger.aig ] || { echo "$W: MODEL_ERROR"; exit 2; }
r=$(cd $W && timeout $TO yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; int -v" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "Property proved|asserted in frame" | tail -1)
case "$r" in *"Property proved"*) echo "PROVED_UNBOUNDED $W  (${r##*Time = })"; exit 0;; *"asserted in frame"*) echo "DISPROVED $W :: $r"; exit 1;; *) echo "NOT_PROVED $W (no result in ${TO}s)"; exit 3;; esac
# SPDX-License-Identifier: Apache-2.0
