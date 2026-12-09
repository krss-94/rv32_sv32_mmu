#!/usr/bin/env bash
# Host unit test of the rand_rt.c handler (x86 gcc -m32 freestanding, no libc). usage: bash tests_py/host_rp/run.sh   -> prints "retry skip ra fixed_ok nosfence_retries failures"
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd); S=$H/../../sw/mmu; T=$(mktemp -d)
python3 - "$S/pt_build.c" "$T/pt_host.c" <<'PY'
import re,sys
s=open(sys.argv[1]).read(); s=re.sub(r'__asm__ volatile\([^;]*\);','(void)0;',s,flags=re.S); open(sys.argv[2],'w').write(s)
PY
cp "$S"/mmu.h "$S"/tl.h "$T"/ 2>/dev/null || true
gcc -m32 -ffreestanding -nostdlib -static -O1 -w -I"$S" -DRP_HOST -DPT_L0_POOL=10 -o "$T/host_rp" "$H/host_rp.c" "${RT:-$S/rand/rand_rt.c}" "$T/pt_host.c" -Wl,--build-id=none
"$T/host_rp"
