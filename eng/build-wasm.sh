#!/usr/bin/env bash
# The Linux counterpart of eng/build-wasm.ps1: build the browser bundle into
# bin/wasm, the compiler through the .NET WebAssembly SDK and the VM through
# the Emscripten toolchain that the same wasm-tools workload installs.
#
#   eng/build-wasm.sh [--configuration Debug|Release] [--output-directory DIR]
#                     [--skip-runtime] [--test]
#
# --skip-runtime builds only the compiler: the page then compiles but cannot
# run what it compiles. --test also builds the runtime's portable tests with
# Emscripten and runs them under Node: the f64 math and number formatting
# against the recorded f64 results.
set -euo pipefail

# Reproducible across checkout paths (each component's eng/ReproducibleBuild.props): the .NET builds below map the
# repository root out of the paths they embed, so the same commit built in two directories gives the
# same bytes.
export ContinuousIntegrationBuild=true

configuration="Release"
output_directory=""
skip_runtime=""
run_tests=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --configuration)
      [[ $# -ge 2 ]] || { echo "error: --configuration needs a value" >&2; exit 2; }
      configuration="$2"; shift 2 ;;
    --output-directory)
      [[ $# -ge 2 ]] || { echo "error: --output-directory needs a value" >&2; exit 2; }
      output_directory="$2"; shift 2 ;;
    --skip-runtime) skip_runtime=1; shift ;;
    --test) run_tests=1; shift ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
case "${configuration,,}" in
  debug) configuration="Debug" ;;
  release) configuration="Release" ;;
  *) echo "error: --configuration must be Debug or Release" >&2; exit 2 ;;
esac
if [[ -n "$run_tests" && -n "$skip_runtime" ]]; then
  echo "error: --test runs the runtime's tests, so it cannot be combined with --skip-runtime" >&2
  exit 2
fi

run() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}
require() {
  command -v "$1" >/dev/null 2>&1 || { echo "error: required command '$1' was not found. $2" >&2; exit 1; }
}

require dotnet "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."
if [[ -n "$run_tests" ]]; then
  # Taken before the Emscripten packs put their own Node first on PATH: the
  # tests need a Node with WebAssembly exception handling, as the pages do.
  require node "Install Node 24 to run the WebAssembly tests."
  test_node="$(command -v node)"
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
vm="$root/components/caldril-vm"
compiler_project="$root/components/caldril-compiler/src/csharp/tools/caldril-compile/caldril-compile.csproj"
browser_project="$root/components/caldril-compiler/src/csharp/tools/caldril-browser/caldril-browser.csproj"

[[ -n "$output_directory" ]] || output_directory="$root/bin/wasm"
mkdir -p "$(dirname "$output_directory")"
output_directory="$(cd "$(dirname "$output_directory")" && pwd)/$(basename "$output_directory")"
case "$output_directory" in
  "$root"/*) ;;
  *) echo "error: refusing to replace the output directory '$output_directory' outside the repository" >&2; exit 1 ;;
esac

# One workload supplies both halves of this bundle.
(cd "$root/components/caldril-compiler" && dotnet workload list) | grep -qE '^\s*wasm-tools\s' ||
  { echo "error: the 'wasm-tools' workload is not installed. Run 'dotnet workload install wasm-tools'." >&2; exit 1; }

echo "Building the $configuration browser bundle"
rm -rf "$output_directory"

run dotnet publish "$browser_project" --configuration "$configuration" "-p:WasmAppDir=$output_directory"

# The compiler resolves its runtime library by path, so the page fetches it and
# writes it into the virtual file system before compiling. It is built here, so
# this script needs no native package.
mkdir -p "$output_directory/std"
(cd "$output_directory" && run dotnet run --project "$compiler_project" --configuration "$configuration" -- \
  compile "$root/components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/Caldril.TypeScript.Runtime.rproj" --output "$output_directory/std/Caldril.TypeScript.Runtime.rhil")

# The TypeScript page compiles the repository's own example in the browser.
mkdir -p "$output_directory/examples"
cp "$root/examples/familytree.ts" "$output_directory/examples/"

bundle_files=(
  index.html main.js typescript.html typescript.js
  caldril-compiler.js caldril-wire.js
  examples/familytree.ts
  _framework/dotnet.js _framework/caldril-browser.wasm
  std/Caldril.TypeScript.Runtime.rhil std/TypeScript.declarations
)

if [[ -z "$skip_runtime" ]]; then
  # The VM is C++, so it goes through Emscripten rather than the .NET
  # WebAssembly SDK: the toolchain the wasm-tools workload installed, the
  # same release (3.1.56) as on Windows, so it needs no separate emsdk.
  dotnet_root="$(dirname "$(readlink -f "$(command -v dotnet)")")"
  packs="$dotnet_root/packs"
  [[ -d "$packs" ]] || { echo "error: no .NET packs directory at '$packs'. Install wasm-tools (scripts/setup/linux.sh)." >&2; exit 1; }
  version="$(find "$packs" -maxdepth 1 -name 'Microsoft.NET.Runtime.Emscripten.*.Sdk.linux-x64' -printf '%f\n' |
    sed -E 's/^Microsoft\.NET\.Runtime\.Emscripten\.([0-9.]+)\.Sdk\.linux-x64$/\1/' | sort -V | tail -1)"
  [[ -n "$version" ]] || { echo "error: no Emscripten SDK pack under '$packs'. Install wasm-tools (scripts/setup/linux.sh)." >&2; exit 1; }

  # The newest version of one component's pack; the components of one
  # Emscripten release ship as separate packs and must be used as a set.
  pack() {
    local directory="$packs/Microsoft.NET.Runtime.Emscripten.$version.$1.linux-x64"
    [[ -d "$directory" ]] || return 1
    local newest
    newest="$(ls "$directory" | sort -V | tail -1)"
    [[ -n "$newest" ]] || return 1
    echo "$directory/$newest/tools"
  }
  emscripten_sdk="$(pack Sdk)" || { echo "error: the Emscripten Sdk pack for $version is missing" >&2; exit 1; }
  emscripten_node="$(pack Node)" || { echo "error: the Emscripten Node pack for $version is missing" >&2; exit 1; }
  emscripten_cache="$(pack Cache)" || { echo "error: the Emscripten Cache pack for $version is missing" >&2; exit 1; }
  # Windows has a Python pack; on Linux the workload expects the system's.
  if emscripten_python="$(pack Python)"; then
    python="$emscripten_python/bin/python3"
    [[ -x "$python" ]] || python="$emscripten_python/python3"
  else
    require python3 "Install Python 3 for Emscripten."
    python="$(command -v python3)"
  fi
  echo "Using Emscripten $version from $emscripten_sdk"

  toolchain_file="$emscripten_sdk/emscripten/cmake/Modules/Platform/Emscripten.cmake"
  [[ -f "$toolchain_file" ]] || { echo "error: the Emscripten CMake toolchain was not found at '$toolchain_file'" >&2; exit 1; }
  require cmake "Install CMake 3.25 or later."
  require ninja "Install Ninja."

  # emcc reads its tool locations from the config file in the SDK pack, which
  # reads them back out of these variables. A subshell keeps them, and the
  # packs' Node at the front of PATH, from outliving this build.
  (
    export EMSDK_PYTHON="$python"
    export DOTNET_EMSCRIPTEN_LLVM_ROOT="$emscripten_sdk/bin"
    export DOTNET_EMSCRIPTEN_BINARYEN_ROOT="$emscripten_sdk"
    export DOTNET_EMSCRIPTEN_NODE_JS="$emscripten_node/bin/node"
    export EM_CONFIG="$emscripten_sdk/emscripten/.emscripten"
    export EM_CACHE="$emscripten_cache/emscripten/cache"
    export EM_FROZEN_CACHE=1
    export PATH="$emscripten_sdk/emscripten:$emscripten_sdk/bin:$emscripten_node/bin:$PATH"

    build="$vm/out/build/emscripten"
    run cmake -S "$vm" -B "$build" -G Ninja "-DCMAKE_TOOLCHAIN_FILE=$toolchain_file" \
      "-DCMAKE_BUILD_TYPE=$configuration" -DBUILD_TESTING=OFF
    # The second target is a module that links the same host with a C++
    # service of its own, which the browser tests drive
    # (components/caldril-vm/tests/browser/native-service-wasm.test.mjs); it is not bundled.
    run cmake --build "$build" --target rill_vm_browser rill_vm_native_service_test

    if [[ -n "$run_tests" ]]; then
      # The platform-independence tests, built by the same
      # toolchain as the runtime and run under Node, where the native build
      # runs them under CTest.
      run cmake --build "$build" --target rill_vm_portable_tests
      run "$test_node" "$build/portable-tests/rill_vm_portable_tests.js"
    fi

    for artifact in caldril-vm.js caldril-vm.wasm; do
      [[ -f "$build/$artifact" ]] || { echo "error: the VM build completed without producing '$build/$artifact'" >&2; exit 1; }
      cp "$build/$artifact" "$output_directory/"
    done
  )
  for script in caldril-runtime.js caldril-worker.js caldril-service-bridge.js caldril-files.js; do
    cp "$vm/src/tools/browser/$script" "$output_directory/"
  done
  bundle_files+=(caldril-vm.js caldril-vm.wasm caldril-runtime.js caldril-worker.js caldril-service-bridge.js caldril-files.js)
fi

for required in "${bundle_files[@]}"; do
  [[ -f "$output_directory/$required" ]] || { echo "error: the browser bundle is missing '$required'" >&2; exit 1; }
done

echo "Browser bundle written to $output_directory"
echo "Serve it over HTTP, not from disk: npm run dev"
