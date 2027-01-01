#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Compare the TypeScript checkers" "Collect both sides, then compare the selected fixtures. Pass --std to include compilation safety."
OPTIONS=(
  "--upstream|path|Pinned TypeScript checkout with tsc/testdata"
  "--native|path|Native tscheck worker built with the pinned overlay"
  "--out-dir|path|Capture and report directory"
  "--caldril|path|Caldril.TypeScript.Frontend.Tests.dll (default: compiler Debug build)"
  "--filter|string|Regular expression on suite-relative paths"
  "--std|path|Directory with the Caldril.TypeScript.Runtime module for the safety sweep"
  "--jobs|int|Number of workers (default: 2)"
  "--timeout|int|Seconds per fixture or project (default: 600)"
  "--help|help|Show this help"
)
rl_parse "$@"
[[ -n "$opt_upstream" && -n "$opt_native" && -n "$opt_out_dir" ]] || rl_die "--upstream, --native and --out-dir are required"
jobs="${opt_jobs:-2}"
timeout="${opt_timeout:-600}"
(( jobs > 0 && timeout > 0 )) || rl_die "--jobs and --timeout must be positive"
compiler="$RL_ROOT/components/caldril-compiler"
suite="$compiler/src/csharp/tools/TypeScriptGrammarCheck/reference-go/tscheck"
caldril="${opt_rill:-$compiler/tests/Caldril.TypeScript.Frontend.Tests/bin/Debug/net10.0/Caldril.TypeScript.Frontend.Tests.dll}"
selection=("$opt_out_dir" --upstream "$opt_upstream")
[[ -z "$opt_filter" ]] || selection+=(--filter "$opt_filter")
collect=(python3 -B "$suite/collect.py" "${selection[@]}" --jobs "$jobs" --timeout "$timeout")
rl_run "${collect[@]}" --native "$opt_native"
rl_run "${collect[@]}" --caldril "$caldril"
if [[ -n "$opt_std" ]]; then
  selection+=(--safety-native "$opt_native" --safety-dll "$caldril" --std "$opt_std" --safety-jobs "$jobs")
fi
rl_run python3 -B "$suite/compare.py" "${selection[@]}"
