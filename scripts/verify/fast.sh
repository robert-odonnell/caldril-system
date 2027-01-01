#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
rl_usage "Verify a handover" "Run the curated tests in scripts/verify/fast.json against current builds and report wall time per group."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"
exec node "$RL_ROOT/scripts/verify/fast.mjs"
