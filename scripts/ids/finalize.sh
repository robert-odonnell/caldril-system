#!/usr/bin/env bash
# Number the pending provisional ids (eng/ids.ps1 finalize; engineering/ids/README.html).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Number the pending provisional ids" "Gives each pending line of engineering/ids/*.ids the next number in file order, rewrites every <prefix>-<ULID> in the repository to <prefix>-<number> and renames files named with one (engineering/ids/README.html, PowerShell 7)."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
rl_run pwsh -NoProfile -File "$RL_ROOT/eng/ids.ps1" -Command finalize
