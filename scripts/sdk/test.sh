#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the packaged Emscripten host SDK" "Builds and runs a standalone browser host using bin/sdk from the Linux package.build."
OPTIONS=("--help|help|Show this help")
rl_parse "$@"

[[ "$(uname -s)" == Linux ]] || rl_die "the Emscripten host SDK is packaged on Linux only"
sdk="$RL_ROOT/bin/sdk"
[[ -f "$sdk/caldril-sdk.json" ]] || rl_die "no host SDK in $sdk; run 'rl run package.build' first"
rl_require dotnet "Install the .NET 10 SDK and wasm-tools workload (scripts/setup/linux.sh)."
rl_require node "Install Node 24 (scripts/setup/linux.sh)."
test_node="$(command -v node)"

require() { rl_require "$@"; }
source "$RL_ROOT/scripts/dev/emscripten.sh"
emscripten_discover
emscripten_export

# Configure outside the checkout against a relocated SDK and checked-in guest
# modules. The project does not see the VM source tree or the browser bundle.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp -R "$sdk" "$work/sdk"
cp -R "$RL_ROOT/eng/fixtures/wasm-sdk" "$work/consumer"
seeds="$RL_ROOT/components/caldril-vm/tests/fuzz/seeds"
mkdir -p "$work/consumer/program/std"
cp "$seeds/library.rmod" "$work/consumer/program/"
cp "$seeds/lib/"{Std,Prelude}.rmod "$work/consumer/program/std/"

cd "$work"
rl_run emcmake cmake -S consumer -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  "-DCaldrilHost_DIR=$work/sdk/lib/cmake/CaldrilHost"
rl_run cmake --build build --verbose
rl_run "$test_node" --test consumer/consumer.test.mjs
