#!/usr/bin/env bash
# Build the browser bundle into bin/wasm (eng/build-wasm.sh).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the browser bundle" "Builds the compiler for browser-wasm and the VM with the Emscripten toolchain of the .NET wasm-tools workload into bin/wasm (eng/build-wasm.sh; eng/build-wasm.ps1 on Windows)."
OPTIONS=(
  "--config|enum|Build configuration (default: release)|debug release"
  "--output-directory|path|The directory the bundle is written to; it is replaced (default: bin/wasm)"
  "--skip-runtime|switch|Build only the compiler, leaving the runtime out of the bundle"
  "--test|switch|Also build the runtime's portable tests with Emscripten and run them under Node"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_heavy "the browser bundle build (wasm.build)" "$@"

command=(bash "$RL_ROOT/eng/build-wasm.sh" --configuration "$(rl_cmake_config "${opt_config:-release}")")
[[ -z "$opt_output_directory" ]] || command+=(--output-directory "$opt_output_directory")
[[ -z "$opt_skip_runtime" ]] || command+=(--skip-runtime)
[[ -z "$opt_test" ]] || command+=(--test)
rl_run "${command[@]}"
