#!/usr/bin/env bash
# Build the browser-wasm compiler and package it (eng/publish-compiler-wasm.mjs).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Publish the compiler's wasm package" "Builds caldril-browser (the compiler for browser-wasm, without the VM) into artifacts/bundles/compiler-wasm, then writes the npm-style package @caldril/compiler-wasm to artifacts/packages/caldril-compiler-wasm: the framework files the boot configuration names with their .br, caldril-compiler.js and .d.ts, std/Caldril.TypeScript.Runtime.rhil, std/TypeScript.declarations with its .br, package.json and manifest.json (commit, dirty, formats, files with size and sha256). The package is loaded in Node and checks program and library compilation and host linking before it replaces the output (eng/publish-compiler-wasm.mjs)."
OPTIONS=(
  "--config|enum|Build configuration (default: release)|debug release"
  "--bundle|path|Package this already-built bundle (for example bin/wasm) instead of building one"
  "--out|path|The package directory; it is replaced (default: artifacts/packages/caldril-compiler-wasm)"
  "--tarball|switch|Also write the package as an npm tarball beside the directory (npm pack)"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require node "Install Node 24 (scripts/setup/linux.sh)."
bundle="$opt_bundle"
if [[ -z "$bundle" ]]; then
  bundle="$RL_ROOT/artifacts/bundles/compiler-wasm"
  rl_run bash "$RL_ROOT/eng/build-wasm.sh" --configuration "$(rl_cmake_config "${opt_config:-release}")" \
    --skip-runtime --output-directory "$bundle"
fi
arguments=(node "$RL_ROOT/eng/publish-compiler-wasm.mjs" --bundle "$bundle")
[[ -z "$opt_out" ]] || arguments+=(--out "$opt_out")
[[ -z "$opt_tarball" ]] || arguments+=(--tarball)
rl_run "${arguments[@]}"
