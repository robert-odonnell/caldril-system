#!/usr/bin/env bash
# Fail when a copy of the declared intrinsic table differs from what the table gives.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Check the intrinsic table's copies" "Fails when a file generated from caldril-contracts/intrinsics.json differs from what the table gives (rl run intrinsics.generate writes them; engineering/intrinsic-table-design.html)."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require dotnet "Install the .NET 10 SDK (scripts/setup/linux.sh)."
rl_run dotnet run "$RL_ROOT/scripts/intrinsics/generate.cs" -- --root "$RL_ROOT" --check
