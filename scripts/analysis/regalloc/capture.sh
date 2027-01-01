#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
out=${1:-.tmp/regalloc}
mkdir -p "$out"
bench=components/caldril-vm/hosting/dotnet/benchmarks/prepared-program
programs=components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Programs
export LD_LIBRARY_PATH="$PWD/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

g++-15 -std=c++20 -O2 -Wall -Wextra -Wpedantic -Werror -Wno-return-type -Icomponents/caldril-vm/include \
    scripts/analysis/regalloc/trace-policy.cpp -Lbin -lcaldril_host -o "$out/trace-policy"
bin/caldril-compile compile --level 4 "$bench/policy.ts" -o "$out/policy.rmod"
bin/caldril-compile compile --level 4 "$bench/ScopeFacade.rproj" -o "$out/ScopeFacade.rhil"
bin/caldril-compile compile --level 4 "$bench/ScopePolicy.rproj" -r "$out/ScopeFacade.rhil" -o "$out/ScopePolicy.rhil"
bin/caldril-compile link --level 4 --host ScopePolicy --entry scopes.ts.check \
    -r "$out/ScopePolicy.rhil" -r "$out/ScopeFacade.rhil" -o "$out/ScopePolicy.rmod"

for scenario in set 3 30; do
    module="$out/policy.rmod"
    if [[ $scenario != set ]]; then
        module="$out/ScopePolicy.rmod"
    fi
    "$out/trace-policy" "$scenario" "$module" \
        > "$out/$scenario.out" 2> "$out/$scenario.trace"
done

for fixture in grid-astar access-policies; do
    bin/caldril-compile compile --level 4 "$programs/$fixture/"*.rproj -o "$out/$fixture.rmod"
    bin/caldril-trace "$out/$fixture.rmod" --allow all \
        > "$out/$fixture.out" 2> "$out/$fixture.trace"
    cmp "$out/$fixture.out" "$programs/$fixture/expected.txt"
done
for module in "$out/"{policy,ScopePolicy,grid-astar,access-policies}.rmod; do
    bin/caldril-disassemble "$module" > "$out/$(basename "$module" .rmod).caldril-disassemble"
done

export MSBUILDDISABLENODEREUSE=1 DOTNET_CLI_USE_MSBUILD_SERVER=0 UseSharedCompilation=false
dotnet build scripts/analysis/regalloc/rmod --nologo -v q
tool=scripts/analysis/regalloc/rmod/bin/Debug/net10.0/rmod
for module in "$out/"{policy,ScopePolicy,grid-astar,access-policies}.rmod; do
    "$tool" dump "$module" > "$out/$(basename "$module" .rmod).json"
done
python3 scripts/analysis/regalloc/count.py "$out"
