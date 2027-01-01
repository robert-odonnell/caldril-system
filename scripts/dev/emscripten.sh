# The Emscripten toolchain of the .NET wasm-tools workload, for Linux builds and SDK tests.
# Sourced, not run. The lines between the markers are copied verbatim from eng/build-wasm.sh, which
# stays the CI path; scripts/verify/dev-build.test.mjs fails when the two copies differ.
# shellcheck shell=bash

emscripten_discover() {
  # --- begin copy of eng/build-wasm.sh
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
  # --- end copy
}

emscripten_export() {
  # --- begin copy of eng/build-wasm.sh
  export EMSDK_PYTHON="$python"
  export DOTNET_EMSCRIPTEN_LLVM_ROOT="$emscripten_sdk/bin"
  export DOTNET_EMSCRIPTEN_BINARYEN_ROOT="$emscripten_sdk"
  export DOTNET_EMSCRIPTEN_NODE_JS="$emscripten_node/bin/node"
  export EM_CONFIG="$emscripten_sdk/emscripten/.emscripten"
  export EM_CACHE="$emscripten_cache/emscripten/cache"
  export EM_FROZEN_CACHE=1
  export PATH="$emscripten_sdk/emscripten:$emscripten_sdk/bin:$emscripten_node/bin:$PATH"
  # --- end copy
}
