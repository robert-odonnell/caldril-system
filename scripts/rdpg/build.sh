#!/usr/bin/env bash
# Build rdpg, the lexer and parser generator (components/caldril-rdpg/Rdpg.sln).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build rdpg" "Builds components/caldril-rdpg/Rdpg.sln: the generator, its runtime, the source generator, the tiny-language example and the tests."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--help|help|Show this help"
)
rl_parse "$@"

configuration="$(rl_cmake_config "${opt_config:-debug}")"
cd "$RL_ROOT/components/caldril-rdpg"
rl_run dotnet build Rdpg.sln --configuration "$configuration" --nologo
