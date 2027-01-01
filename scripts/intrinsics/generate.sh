#!/usr/bin/env bash
# Generate every copy of the declared intrinsic table (caldril-contracts/intrinsics.json).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Generate the intrinsic table's copies" "Writes the VM's catalogue and dispatch, the assembler's catalogue, the lifecycle ledger and the TypeScript profile's String members from caldril-contracts/intrinsics.json (scripts/intrinsics/generate.cs; engineering/intrinsic-table-design.html)."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require dotnet "Install the .NET 10 SDK (scripts/setup/linux.sh)."
rl_run dotnet run "$RL_ROOT/scripts/intrinsics/generate.cs" -- --root "$RL_ROOT"
