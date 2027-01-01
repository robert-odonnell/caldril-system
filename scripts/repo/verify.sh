#!/usr/bin/env bash
# Run the clean-clone gate (eng/verify-linux.sh).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Run the clean-clone gate" "The VM and .NET test suites in both tiers (everyday and weekly), the packaged build and the packaged examples (eng/verify-linux.sh; eng/verify-windows.ps1 on Windows)."
OPTIONS=(
  "--with-wasm|switch|Also build the browser bundle with its portable tests and run the browser tests"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "the full gate (repo.verify)" "$@"

echo "Test tier: everyday and weekly. For a change, use rl run verify.affected."
rl_run bash "$RL_ROOT/eng/verify-linux.sh"
if [[ -n "$opt_with_wasm" ]]; then
  rl_run bash "$RL_ROOT/scripts/wasm/build.sh" --test
  rl_run bash "$RL_ROOT/scripts/wasm/test.sh"
fi
