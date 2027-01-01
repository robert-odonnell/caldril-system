#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build and check the Caldril embedding package" "Stage this platform's native engines, pack the combined NuGet file or check it with clean consumers."
OPTIONS=(
  "--mode|enum|Build stage (default: native)|native pack test"
  "--version|string|NuGet version (default: 0.1.0-preview.1)"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "the Caldril embedding build" "$@"
rl_run pwsh -NoProfile -File "$RL_ROOT/scripts/embedding/build.ps1" -Mode "${opt_mode:-native}" -Version "${opt_version:-0.1.0-preview.1}"
