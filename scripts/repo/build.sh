#!/usr/bin/env bash
# Build everything: the VM, rdpg, the compiler, hosting, bin/ and the browser bundle.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build everything" "Builds the VM's Debug build (the tests' pinned VM), rdpg, the compiler and the hosting library, the packaged toolchain in bin/, and the browser bundle in bin/wasm (which must follow the bin/ build)."
OPTIONS=(
  "--config|enum|Configuration of bin/ and the browser bundle (default: release)|debug release"
  "--skip-wasm|switch|Leave the browser bundle out"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "a full build (repo.build)" "$@"

config="${opt_config:-release}"
scripts="$RL_ROOT/scripts"
rl_run bash "$scripts/vm/build.sh" --config debug
rl_run bash "$scripts/rdpg/build.sh"
rl_run bash "$scripts/compiler/build.sh"
rl_run bash "$scripts/hosting/build.sh"
rl_run bash "$scripts/package/build.sh" --config "$config"
[[ -n "$opt_skip_wasm" ]] || rl_run bash "$scripts/wasm/build.sh" --config "$config"
