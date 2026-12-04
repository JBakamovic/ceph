#!/bin/bash
# Usage: msgr-summary.sh <label> <runs>
L=$1; R=$2
for i in $(seq 1 $R); do d=/home/dev/perf-msgr/$L-$i
  us=$(grep -oE 'run time [0-9]+' $d/client.out | awk '{print $3}')
  awk -F, -v us=$us -v L=$L -v i=$i '$3=="task-clock"{t=$1} $3=="instructions"{n=$1} $3=="cycles"{c=$1}
    END{printf "%s run %d: %6.0f msg/s  client cpu=%5.1fs  instr/msg=%6.0f  cycles/msg=%6.0f\n", L, i, 200000/(us/1e6), t/1000, n/200000, c/200000}' $d/client.stat
done | tee /tmp/sum.$L
awk '{m+=$4; s+=$4*$4; n++} END{mu=m/n; printf "%s mean %.0f msg/s, stdev %.0f (%.1f%%)\n", "'$L'", mu, sqrt(s/n-mu*mu), 100*sqrt(s/n-mu*mu)/mu}' /tmp/sum.$L
