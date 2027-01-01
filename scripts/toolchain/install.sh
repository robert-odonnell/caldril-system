#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Install the Release Caldril toolchain" "Build from a clean checkout and switch all six tools together. No profiles are changed."
OPTIONS=(
  "--prefix|path|Installation prefix (default: ~/.local)"
  "--help|help|Show this help"
)
rl_parse "$@"

# Keep bin/ stable until the copy finishes. package.build inherits this lock.
rl_heavy "the toolchain install (toolchain.install)" "$@"
rl_run node "$RL_ROOT/scripts/toolchain/install.mjs" install "${opt_prefix:-$HOME/.local}"
