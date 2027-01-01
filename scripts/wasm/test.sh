#!/usr/bin/env bash
# Run the browser VM's tests under Node (the bash counterpart of eng/test-browser.ps1).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the browser bundle under Node" "Runs components/caldril-vm/tests/browser/*.test.mjs and the browser compiler's components/caldril-compiler/tests/browser/*.test.mjs: services (page and C++), the file system, the Node host, f64 math parity against the native VM, and child isolate heap quotas on both VMs, --allow and the hardening proofs and the C0 charges on both VMs, the metadata forgery refusal, and the demos' grants. They need bin/ (scripts/package/build.sh), the Emscripten VM build (scripts/wasm/build.sh), and the Debug VM build's rill_host_conformance (scripts/vm/build.sh), which the metadata forgery test drives."
OPTIONS=(
  "--build|switch|Build the packaged toolchain, the Debug ABI conformance client and the browser bundle (with its portable tests) first"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require node "Install Node 24 (scripts/setup/linux.sh)."
if [[ -n "$opt_build" ]]; then
  rl_run bash "$RL_ROOT/eng/build-linux.sh"
  rl_run bash "$RL_ROOT/scripts/vm/build.sh" --target rill_host_conformance
  rl_run bash "$RL_ROOT/eng/build-wasm.sh" --test
fi

cd "$RL_ROOT"
rl_run node --test \
  components/caldril-vm/tests/browser/typescript-compiler.test.mjs \
  components/caldril-compiler/tests/browser/runtime-library-alone.test.mjs \
  components/caldril-compiler/tests/browser/compile-options.test.mjs \
  components/caldril-compiler/tests/browser/prepare-typescript.test.mjs \
  components/caldril-vm/tests/browser/constructor-capture.test.mjs \
  components/caldril-vm/tests/browser/module-files-wasm.test.mjs \
  components/caldril-vm/tests/browser/native-isolates-wasm.test.mjs \
  components/caldril-vm/tests/browser/async-faults-wasm.test.mjs \
  components/caldril-vm/tests/browser/trap-details-wasm.test.mjs \
  components/caldril-vm/tests/browser/service-bridge.test.mjs \
  components/caldril-vm/tests/browser/service-wasm.test.mjs \
  components/caldril-vm/tests/browser/native-service-wasm.test.mjs \
  components/caldril-vm/tests/browser/filesystem-wasm.test.mjs \
  components/caldril-vm/tests/browser/node-host-wasm.test.mjs \
  components/caldril-vm/tests/browser/json-intrinsic-wasm.test.mjs \
  components/caldril-vm/tests/browser/regex-wasm.test.mjs \
  components/caldril-vm/tests/browser/open-intrinsics-wasm.test.mjs \
  components/caldril-vm/tests/browser/math-wasm.test.mjs \
  components/caldril-vm/tests/browser/isolate-heap-quota-wasm.test.mjs \
  components/caldril-vm/tests/browser/isolate-provenance-wasm.test.mjs \
  components/caldril-vm/tests/browser/allow-wasm.test.mjs \
  components/caldril-vm/tests/browser/hardening-wasm.test.mjs \
  components/caldril-vm/tests/browser/metering-wasm.test.mjs \
  components/caldril-vm/tests/browser/host-result-assertions.test.mjs \
  components/caldril-vm/tests/browser/metadata-conformance.test.mjs \
  components/caldril-vm/tests/browser/demo-grants.test.mjs
