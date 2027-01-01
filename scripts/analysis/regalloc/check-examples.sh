#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
out=${1:-.tmp/regalloc}
mkdir -p "$out/hand"
tool=scripts/analysis/regalloc/rmod/bin/Debug/net10.0/rmod
examples=scripts/analysis/regalloc/examples
export LD_LIBRARY_PATH="$PWD/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

python3 "$examples/assemble.py" scopes "$out/ScopePolicy.json" > "$out/hand/scopes-edits.json"
"$tool" rewrite "$out/ScopePolicy.rmod" "$out/hand/scopes-edits.json" "$out/hand/ScopePolicy.rmod"
python3 "$examples/assemble.py" grid "$out/grid-astar.json" > "$out/hand/grid-edits.json"
"$tool" rewrite "$out/grid-astar.rmod" "$out/hand/grid-edits.json" "$out/hand/grid-astar.rmod"

for scenario in 3 30; do
    "$out/trace-policy" "$scenario" "$out/hand/ScopePolicy.rmod" \
        > "$out/hand/$scenario.out" 2> "$out/hand/$scenario.trace"
    cmp "$out/$scenario.out" "$out/hand/$scenario.out"
done
bin/caldril-trace "$out/hand/grid-astar.rmod" --allow all \
    > "$out/hand/grid-astar.out" 2> "$out/hand/grid-astar.trace"
cmp "$out/grid-astar.out" "$out/hand/grid-astar.out"
python3 "$examples/v7.py" "$out"
