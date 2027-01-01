#!/usr/bin/env bash
# Test rdpg (components/caldril-rdpg/Rdpg.sln).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test rdpg" "Runs rdpg's test projects. Rdpg.Framework.Tests (net48) runs on Windows only."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--filter|string|A dotnet test --filter expression, e.g. FullyQualifiedName~Lexer"
  "--no-build|switch|Test the existing build without restoring or building"
  "--help|help|Show this help"
)
rl_parse "$@"

command=(dotnet test Rdpg.sln --configuration "$(rl_cmake_config "${opt_config:-debug}")" --nologo)
[[ -z "$opt_no_build" ]] || command+=(--no-build --no-restore)
[[ -z "$opt_filter" ]] || command+=(--filter "$opt_filter")
cd "$RL_ROOT/components/caldril-rdpg"
rl_run "${command[@]}"
