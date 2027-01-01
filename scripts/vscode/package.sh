#!/usr/bin/env bash
# Package the VS Code extension as a .vsix (components/caldril-compiler/editors/vscode).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Package the VS Code extension" "Builds the extension from its locked npm packages and writes caldril-<version>.vsix, with the version in its package.json. Publishes nothing."
OPTIONS=(
  "--output|path|Directory for the .vsix (default: artifacts/packages)"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require npm "Install Node 24 (rl run setup.linux)."
output="$(realpath -m "${opt_output:-$RL_ROOT/artifacts/packages}")"
mkdir -p "$output"
cd "$RL_ROOT/components/caldril-compiler/editors/vscode"
rl_run npm ci
version="$(node -p 'require("./package.json").version')"
# vsce compiles the extension first (vscode:prepublish).
rl_run node node_modules/@vscode/vsce/vsce package --allow-missing-repository --out "$output/caldril-$version.vsix"
