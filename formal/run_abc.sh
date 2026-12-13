#!/usr/bin/env bash
# Formal driver: sby generates the AIGER model (its abc-engine wrapper is broken with Yosys 0.33),
# then yosys-abc runs BMC (bounded) and PDR (unbounded proof) directly.
# usage: run_abc.sh <sbyfile> <task> [bmc_depth]    (task is a *_bmc task from the sby file)
set -u
F=$1; T=$2; D=${3:-20}
W=$(basename $F .sby)_$T
rm -rf $W
sby -f $F $T >/tmp/sby_$W.log 2>&1
AIG=$W/model/design_aiger.aig
[ -f $AIG ] || { echo "$W: MODEL_ERROR (see /tmp/sby_$W.log)"; exit 2; }
b=$(cd $W && timeout ${BMC_TIMEOUT:-100} yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; bmc3 -F $D -v" 2>&1 | grep -E "No output asserted|asserted in frame|Output [0-9]+ of miter was asserted" | tail -1)
p=$(cd $W && timeout 10 yosys-abc -c "read_aiger model/design_aiger.aig; fold; strash; pdr -v" 2>&1 | grep -E "Property proved|Property DISPROVED|Output [0-9]+ was asserted|Reached|timeout|UNDECIDED" | tail -1)
echo "$W: BMC(depth $D): ${b:-NO_RESULT} | PDR: ${p:-NO_RESULT}"
# exit status: a failed property (BMC or PDR counterexample) or a missing BMC result must fail make/CI
case "${b:-}" in *"asserted in frame"*) exit 1;; "") exit 3;; esac
case "${p:-}" in *DISPROVED*|*"was asserted"*) exit 1;; esac
if [ "${REQUIRE_PDR:-0}" = 1 ]; then case "${p:-}" in *"Property proved"*) ;; *) echo "$W: PDR proof required but not obtained"; exit 4;; esac; fi
exit 0
# SPDX-License-Identifier: Apache-2.0
