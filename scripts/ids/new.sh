#!/usr/bin/env bash
# Mint a provisional id (eng/ids.ps1 new; engineering/ids/README.html).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Mint a provisional id" "Appends a pending ULID line to engineering/ids/<prefix>.ids and prints <prefix>-<ULID>, the id to write until the merge numbers it (engineering/ids/README.html, PowerShell 7)."
OPTIONS=(
  "--prefix|string|The id's prefix: a spec rule prefix such as VM-FIBER"
  "--slug|string|One word naming the id, e.g. child-heap-quota"
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_prefix" ]] || rl_die "--prefix is required"
[[ -n "$opt_slug" ]] || rl_die "--slug is required"
rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
rl_run pwsh -NoProfile -File "$RL_ROOT/eng/ids.ps1" -Command new -Prefix "$opt_prefix" -Slug "$opt_slug"
