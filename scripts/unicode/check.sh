#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Check Unicode case and regex identifier tables" "Checks the VM and TypeScript frontend tables from the vendored Unicode 17.0.0 data."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require dotnet "Install the .NET 10 SDK (scripts/setup/linux.sh)."
rl_run dotnet run "$RL_ROOT/scripts/unicode/generate.cs" -- --root "$RL_ROOT" --check
