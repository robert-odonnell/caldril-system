#!/usr/bin/env bash
# Regenerate the conformance tables (eng/generate-conformance.ps1).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Regenerate the conformance tables" "Rewrites every chapter's conformance table and engineering/conformance-ledger.html from the tests' spec: links (eng/generate-conformance.ps1, PowerShell 7)."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
rl_run pwsh -NoProfile -File "$RL_ROOT/eng/generate-conformance.ps1"
