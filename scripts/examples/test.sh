#!/usr/bin/env bash
# Compile and run every checked-in example through the packaged toolchain.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the examples against the packaged toolchain" "Compiles every examples/*.ts and *.rproj with bin/caldril-compile and runs it with bin/caldril-run (eng/test-examples.ps1, PowerShell 7). Build bin/ first (scripts/package/build.sh)."
OPTIONS=(
  "--bin-path|path|The packaged toolchain to test (default: bin)"
  "--timeout-seconds|int|Per-process time limit for each compile and run, 1-300 (default: 60)"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
command=(pwsh -NoProfile -File "$RL_ROOT/eng/test-examples.ps1")
[[ -z "$opt_bin_path" ]] || command+=(-BinPath "$opt_bin_path")
[[ -z "$opt_timeout_seconds" ]] || command+=(-TimeoutSeconds "$opt_timeout_seconds")
rl_run "${command[@]}"
