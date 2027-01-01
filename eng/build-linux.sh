#!/usr/bin/env bash
# The Linux counterpart of eng/build-windows.ps1: build the compiler and the VM
# tools and collect them in the repository-root bin directory.
#
#   eng/build-linux.sh [--configuration Debug|Release]
#
# The VM is built by GCC 15 through the linux-gcc CMake preset. caldril-compile
# is a native linux-x64 program in Release; caldril-index, and a Debug caldril-compile, are
# self-contained single-file applications. None needs an installed .NET runtime.
# bin/ also holds caldril-disassemble, caldril-run, caldril-trace and caldril-debug,
# libcaldril_host.so beside them (the tools' RPATH is $ORIGIN), and the
# relocatable std directory with the TypeScript runtime library,
# Caldril.TypeScript.Runtime.rhil.
set -euo pipefail

# Reproducible across checkout paths (each component's eng/ReproducibleBuild.props): the .NET builds below map the
# repository root out of the paths they embed, so the same commit built in two directories gives the
# same bytes.
export ContinuousIntegrationBuild=true

configuration="Release"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --configuration)
      [[ $# -ge 2 ]] || { echo "error: --configuration needs a value" >&2; exit 2; }
      configuration="$2"
      shift 2
      ;;
    -h|--help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "error: unknown argument '$1'" >&2; exit 2 ;;
  esac
done
case "${configuration,,}" in
  debug) configuration="Debug" ;;
  release) configuration="Release" ;;
  *) echo "error: --configuration must be Debug or Release" >&2; exit 2 ;;
esac

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "error: this build requires Linux and GCC 15" >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bin="$root/bin"
vm="$root/components/caldril-vm"
staging="$root/.scratch/build-linux/$configuration"
runtime_identifier="linux-x64"

require() {
  command -v "$1" >/dev/null 2>&1 || { echo "error: required command '$1' was not found. $2" >&2; exit 1; }
}
require g++-15 "Install GCC 15 (scripts/setup/linux.sh)."
require cmake "Install CMake 3.25 or later."
require ninja "Install Ninja."
require dotnet "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."
require python3 "Install Python 3 to write SDK provenance."

run() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

# Packaging and the installer share the public command inventory.
commands="$root/scripts/toolchain/commands.json"
command_list() {
  python3 -c 'import json, sys; print(" ".join(json.load(sys.stdin)[sys.argv[1]]))' "$1" < "$commands"
}
managed=$(command_list managed)
native=$(command_list native)
read -ra managed_tools <<< "$managed"
read -ra native_tools <<< "$native"

source "$root/scripts/dev/emscripten.sh"
emscripten_discover
wasm_build="$vm/out/build/emscripten"

echo "Building $configuration artifacts and the Release Emscripten SDK"

(
  emscripten_export
  run cmake -S "$vm" -B "$wasm_build" -G Ninja "-DCMAKE_TOOLCHAIN_FILE=$toolchain_file" \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DRILL_VM_SINGLE_THREADED=ON
  run cmake --build "$wasm_build" --target rill_browser_host rill_stdhost
)

cd "$vm"
run cmake --preset linux-gcc
run cmake --build --preset "linux-gcc-${configuration,,}" --target "${native_tools[@]}" caldril_host rill_stdhost

rm -rf "$staging"
mkdir -p "$staging"

cd "$root/components/caldril-compiler"
for tool in "${managed_tools[@]}"; do
  project="src/csharp/tools/$tool/$tool.csproj"
  form=(-p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true)
  if [[ "$configuration" == Release ]]; then
    form+=(-p:PublishReadyToRun=true)
    # A command-line compile is one short process, so it gains most from having nothing to compile at start.
    [[ "$tool" != caldril-compile ]] || form=(-p:NativeTool=true -p:CopyOutputSymbolsToPublishDirectory=false)
  fi
  # Restore must resolve the same ReadyToRun or native tools that publish will use.
  run dotnet restore "$project" --runtime "$runtime_identifier" "${form[@]}"
  run dotnet publish "$project" --configuration "$configuration" \
    --runtime "$runtime_identifier" --self-contained true --output "$staging/$tool" \
    "${form[@]}" --no-restore
done

mkdir -p "$staging/caldril-compile/std"
# The TypeScript runtime library, built by this caldril-compile, beside it
# (engineering/typescript-evolution/phase-3/34-runtime-library-in-typescript.html).
(cd "$staging/caldril-compile" && run ./caldril-compile compile "$root/components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/Caldril.TypeScript.Runtime.rproj" \
  --output "$staging/caldril-compile/std/Caldril.TypeScript.Runtime.rhil")

rm -rf "$bin"
mkdir -p "$bin"
for tool in "${managed_tools[@]}"; do
  cp -R "$staging/$tool/." "$bin/"
done

native="$root/components/caldril-vm/out/build/linux-gcc/$configuration"
for artifact in "${native_tools[@]}" libcaldril_host.so; do
  [[ -f "$native/$artifact" ]] || { echo "error: the VM build completed without producing '$native/$artifact'" >&2; exit 1; }
  cp "$native/$artifact" "$bin/"
done

# The Host SDK supports native Linux, Emscripten and .NET consumers.
sdk="$bin/sdk"
mkdir -p "$sdk/include/caldril" "$sdk/lib/cmake/CaldrilHost" "$sdk/nuget"
cp "$root/components/caldril-vm/include/caldril/"*.h "$sdk/include/caldril/"
cp "$native/libcaldril_host.so" "$native/librill_stdhost.a" "$sdk/lib/"
run cmake --install "$wasm_build" --component CaldrilBrowserSDK --prefix "$sdk"
# The package's files carry the VM commit's time (PackCompiler.proj says why). Its version names
# the caldril-vm commit, so it is packed only from a clean caldril-vm tree (CONTRACT-HOST-010(5)).
if [[ -z "$(git -C "$vm" status --porcelain)" ]]; then
  vm_time="$(TZ=UTC git -C "$vm" log -1 --format=%cd --date=format-local:%Y-%m-%dT%H:%M:%SZ HEAD)"
  (cd "$root/components/caldril-vm/hosting/dotnet" && run dotnet pack Caldril.Hosting/Caldril.Hosting.csproj \
    --configuration "$configuration" --output "$sdk/nuget" "-p:RillNativeDirectory=$bin" "-p:DeterministicTimestamp=$vm_time")
else
  echo "warning: Caldril.Hosting package not built: caldril-vm has uncommitted changes" >&2
fi

# Compiler packages name the commits they are built from, so they are packed only from clean
# caldril-compiler, caldril-shapes and caldril-rdpg trees; compiler.pack refuses a modified one outright.
if [[ -z "$(git -C "$root/components/caldril-shapes" status --porcelain)" && \
      -z "$(git -C "$root/components/caldril-compiler" status --porcelain)" && \
      -z "$(git -C "$root/components/caldril-rdpg" status --porcelain)" ]]; then
  (cd "$root/components/caldril-compiler" && run dotnet msbuild eng/PackCompiler.proj)
else
  echo "warning: compiler packages not built: caldril-compiler, caldril-shapes or caldril-rdpg has uncommitted changes" >&2
fi

run python3 "$root/eng/write-sdk-manifest.py" "$root" "$sdk" "$version"

for required in "${managed_tools[@]}" "${native_tools[@]}" libcaldril_host.so std/Caldril.TypeScript.Runtime.rhil \
    typescript/lib.es5.d.ts typescript/caldril/lib.profile.d.ts typescript/caldril/Caldril.TypeScript.Runtime/console.ts \
    sdk/include/caldril/caldril_host.h sdk/include/caldril/caldril_native.h sdk/include/caldril/caldril_stdhost.h \
    sdk/include/caldril/services.h sdk/lib/libcaldril_host.so sdk/lib/librill_stdhost.a \
    sdk/include/caldril/caldril_browser_host.h sdk/caldril-sdk.json \
    sdk/lib/wasm/rill_browser_host.o sdk/lib/wasm/librill_ieee754.a sdk/lib/wasm/librill_vm.a \
    sdk/lib/wasm/librill_vm_tool_support.a sdk/lib/wasm/libcaldril_host.a sdk/lib/wasm/librill_stdhost.a \
    sdk/lib/cmake/CaldrilHost/CaldrilHostConfig.cmake sdk/lib/cmake/CaldrilHost/CaldrilHostConfigVersion.cmake \
    sdk/lib/cmake/CaldrilHost/CaldrilBrowserModule.cmake; do
  [[ -f "$bin/$required" ]] || { echo "error: artifact staging did not produce '$bin/$required'" >&2; exit 1; }
done

rm -rf "$staging"
echo "Build artifacts copied to $bin"
