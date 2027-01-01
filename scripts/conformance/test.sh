#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
rl_usage "Test conformance evidence generation" "Checks evidence classification and excludes skipped witnesses."
OPTIONS=("--help|help|Show this help")
rl_parse "$@"
rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
rl_run pwsh -NoProfile -File "$RL_ROOT/eng/test-conformance-generation.ps1"
