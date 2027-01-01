#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Uninstall the Caldril toolchain" "Remove the commands and all versions installed under the prefix."
OPTIONS=(
  "--prefix|path|Installation prefix (default: ~/.local)"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_run node "$RL_ROOT/scripts/toolchain/install.mjs" uninstall "${opt_prefix:-$HOME/.local}"
