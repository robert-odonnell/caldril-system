#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
rl_usage "Run the weekly full verification" "Clone local main into a temporary directory, run both phase gates and write a dated report under /work/caldril/verify-reports/."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "the weekly verification (verify.weekly)" "$@"
exec node "$RL_ROOT/scripts/verify/weekly.mjs"
