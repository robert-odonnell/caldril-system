#!/usr/bin/env bash
# Run isolated compiler mutation targets at idle, outside check-in tests.
set -euo pipefail
ulimit -c 0
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
rl_usage "Fuzz compiler inputs" "Runs deterministic source/type-checker or RMOD mutations in bounded child processes; intended for idle time."
OPTIONS=(
  "--target|enum|Target (default: source)|source module"
  "--level|enum|Source compilation level (default: 4)|2 3 4"
  "--iterations|int|Number of mutations (default: 1000)"
  "--seed|int|Random seed (default: 1)"
  "--output|path|Failure directory (default: artifacts/compiler-fuzz)"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_run dotnet run --project "$RL_ROOT/components/caldril-compiler/fuzz/Caldril.Compiler.Fuzz" --configuration Release -- "$RL_ROOT/components/caldril-compiler" "${opt_target:-source}" "${opt_iterations:-1000}" "${opt_seed:-1}" "${opt_output:-$RL_ROOT/artifacts/compiler-fuzz}" "${opt_level:-4}"
