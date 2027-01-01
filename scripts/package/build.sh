#!/usr/bin/env bash
# Build the packaged toolchain into bin/ (eng/build-linux.sh).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the packaged toolchain into bin/" "Replaces bin/ with caldril-compile, caldril-index, caldril-disassemble, caldril-run, caldril-trace, caldril-debug, libcaldril_host.so, bin/std and the host SDK in bin/sdk (eng/build-linux.sh; eng/build-windows.ps1 on Windows)."
OPTIONS=(
  "--config|enum|Build configuration (default: release)|debug release"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "the packaged build (package.build)" "$@"

rl_run bash "$RL_ROOT/eng/build-linux.sh" --configuration "$(rl_cmake_config "${opt_config:-release}")"
