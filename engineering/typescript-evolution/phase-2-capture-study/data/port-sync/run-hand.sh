#!/bin/sh
# Compiles and runs every hand-written Capture program natively and under WASM (VM cell copy off).
cd $(dirname $0)/hand
B=$(cd ../../bin-dev3 && pwd)
for f in h*.caldril; do
  n=${f%.caldril}
  $B/caldril-compile compile $f -o $n.rmod 2>&1 | head -5
  nat=$(RILL_CELL_COPY=0 timeout 120 $B/caldril-run $n.rmod --module-path $B/std --allow console --allow spawn 2>&1 | head -20)
  was=$(RILL_CELL_COPY=0 RILL_ALLOW=console,spawn RILL_BIN=$B timeout 120 node ../wasm-run-allow.mjs $n.rmod 2>&1 | head -20)
  echo "== $n"; echo "$nat"
  [ "$nat" = "$was" ] && echo "   (WASM: identical)" || { echo "   WASM DIFFERS:"; echo "$was"; }
done
