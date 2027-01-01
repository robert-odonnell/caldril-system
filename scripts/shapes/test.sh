#!/usr/bin/env bash
# Test the shape algebra (components/caldril-shapes/Caldril.Shapes.Tests).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the shape algebra" "Runs the examples, the laws and the comparison with the reference model."
OPTIONS=(
  "--config|enum|Build configuration (default: release)|debug release"
  "--extended|switch|Run the extended profile"
  "--seed|string|The seed of the generated cases"
  "--no-build|switch|Test the existing build without restoring or building"
  "--help|help|Show this help"
)
rl_parse "$@"

command=(dotnet run --project Caldril.Shapes.Tests --configuration "$(rl_cmake_config "${opt_config:-release}")")
[[ -z "$opt_no_build" ]] || command+=(--no-build)
command+=(--)
[[ -z "$opt_extended" ]] || command+=(--extended)
[[ -z "$opt_seed" ]] || command+=(--seed "$opt_seed")
cd "$RL_ROOT/components/caldril-shapes"
rl_run "${command[@]}"
