#!/bin/bash
cd ~/asic/rv32_sv32_asic
mkdir -p archive
: > archive/summary.txt
for f in $(find run/reports -name '6_finish.rpt' | sort); do
  plat=$(echo "$f" | cut -d/ -f3)
  var=$(echo "$f" | cut -d/ -f5)
  cp "$f" "archive/${plat}__${var}__6_finish.rpt"
  awk -v tag="${plat}/${var}" '
    /^Startpoint:/ {sp=$2}
    /^Endpoint:/   {ep=$2}
    /^Path Type:/  {pt=$3}
    /slack \(/ && pt=="max" {
      line=sprintf("%-18s %-34s -> %-34s %s %s", tag, sp, ep, $1, $3)
      if (line != last) print line
      last=line
    }
  ' "$f" >> archive/summary.txt
done
cat archive/summary.txt
