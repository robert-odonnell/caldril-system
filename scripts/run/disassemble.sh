#!/usr/bin/env bash
# Disassemble a compiled module with bin/caldril-disassemble.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Disassemble a compiled module" "Prints a .rmod's tables and bytecode with bin/caldril-disassemble. Build bin/ first (scripts/package/build.sh)."
OPTIONS=(
  "--module|path|The .rmod to disassemble (required)"
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_module" ]] || rl_die "--module is required (see --help)"
[[ -x "$RL_ROOT/bin/caldril-disassemble" ]] || rl_die "'$RL_ROOT/bin/caldril-disassemble' was not found. Build the packaged toolchain first (scripts/package/build.sh)."
rl_run "$RL_ROOT/bin/caldril-disassemble" "$opt_module"
