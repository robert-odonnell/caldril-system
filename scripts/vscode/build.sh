#!/usr/bin/env bash
# Build the VS Code extension (components/caldril-compiler/editors/vscode).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the VS Code extension" "Installs the locked npm packages of components/caldril-compiler/editors/vscode and compiles the extension into its out/ directory."
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require npm "Install Node 24 (rl run setup.linux)."
cd "$RL_ROOT/components/caldril-compiler/editors/vscode"
rl_run npm ci
rl_run npm run compile
