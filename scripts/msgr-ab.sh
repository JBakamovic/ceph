#!/bin/bash
# Usage: msgr-ab.sh <build-dir> <label> <runs>  -- 4 jobs x 32 inflight x 50000 msgs of 4 KiB
B=$1; L=$2; R=$3
for i in $(seq 1 $R); do
  /home/dev/hunt/msgr-bench.sh "$B" "$L-$i" 4096 4 32 50000 > /dev/null
done
/home/dev/hunt/msgr-summary.sh "$L" "$R"
