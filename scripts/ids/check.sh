#!/usr/bin/env bash
# Check the provisional id registers (eng/ids.ps1 check; engineering/ids/README.html).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Check the provisional id registers" "Fails when a register in engineering/ids is malformed or not consecutive, or a <prefix>-<ULID> in the repository is not registered; with --final, also while anything is pending (engineering/ids/README.html, PowerShell 7)."
OPTIONS=(
  "--final|switch|Also fail while any id is pending, as after a merge"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
args=(-Command check)
[[ -z "$opt_final" ]] || args+=(-Final)
rl_run pwsh -NoProfile -File "$RL_ROOT/eng/ids.ps1" "${args[@]}"
