#!/usr/bin/env bash
# The Linux counterpart of eng/test-windows.ps1: build the VM with GCC 15
# (preset linux-gcc) and run its CTest suites, then restore, build and test
# rdpg, the compiler and the .NET hosting library against that VM.
#
#   eng/test-linux.sh [--continue-on-test-failure]
#
# --continue-on-test-failure runs every suite when recording known failures;
# build and setup failures still stop at once, and the result still fails.
set -euo pipefail

continue_on_test_failure=""
for argument in "$@"; do
  case "$argument" in
    --continue-on-test-failure) continue_on_test_failure=1 ;;
    -h|--help)
      sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "error: unknown argument '$argument'" >&2; exit 2 ;;
  esac
done

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "error: this gate requires Linux and GCC 15" >&2
  exit 1
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failures=()

require() {
  command -v "$1" >/dev/null 2>&1 || { echo "error: required command '$1' was not found. $2" >&2; exit 1; }
}
require g++-15 "Install GCC 15 (scripts/setup/linux.sh)."
require cmake "Install CMake 3.25 or later."
require ctest "Install CMake 3.25 or later."
require ninja "Install Ninja."
require dotnet "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."

run() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

# Test suites may fail without stopping the gate; everything else stops it.
run_tests() {
  local status=0
  run "$@" || status=$?
  [[ $status -eq 0 ]] && return 0
  if [[ -n "$continue_on_test_failure" ]]; then
    failures+=("$* (exit $status)")
    echo "warning: test suite failed; continuing to record the remaining suites." >&2
    return 0
  fi
  exit "$status"
}

cd "$root/components/caldril-vm"
run cmake --preset linux-gcc
run cmake --build --preset linux-gcc-debug
run cmake --build --preset linux-gcc-release --target caldril-run caldril-trace caldril-debug caldril-disassemble caldril_host rill_host_conformance rill_package_native_probe
run_tests ctest --preset linux-gcc-debug

runner="$root/components/caldril-vm/out/build/linux-gcc/Release/caldril-run"
[[ -x "$runner" ]] || { echo "error: the VM build completed without producing '$runner'" >&2; exit 1; }
# The whole gate: the everyday tier and the weekly one, whatever passed before.
export RILL_TEST_TIER=all RILL_TEST_FORCE=1
echo "Test tier: everyday and weekly."

# Rdpg.Framework.Tests targets .NET Framework and is Windows only;
# on Linux it builds but is not a test project.
cd "$root/components/caldril-rdpg"
run_tests dotnet test Rdpg.sln --configuration Debug --nologo

cd "$root/components/caldril-shapes"
run dotnet build Caldril.Shapes.slnx --configuration Release --nologo
run_tests dotnet run --project Caldril.Shapes.Tests --configuration Release --no-build

cd "$root/components/caldril-compiler"
run dotnet restore Caldril.Compiler.slnx
run dotnet build Caldril.Compiler.slnx --configuration Debug --no-restore
run_tests dotnet test Caldril.Compiler.slnx --configuration Debug --no-build --no-restore -m:1

# The .NET hosting library and its worked example. The example
# drives the built compiler and libcaldril_host.so out of bin/, so it skips rather
# than fails when the tree has not been built (eng/build-linux.sh).
cd "$root/components/caldril-vm/hosting/dotnet"
run dotnet restore Caldril.Hosting.slnx
run dotnet build Caldril.Hosting.slnx --configuration Debug --no-restore
run_tests dotnet test Caldril.Hosting.slnx --configuration Debug --no-build --no-restore

if [[ ${#failures[@]} -gt 0 ]]; then
  echo "Linux test gate failed:" >&2
  printf ' - %s\n' "${failures[@]}" >&2
  exit 1
fi

echo "Linux GCC 15 and .NET 10 gate passed (test tier: everyday and weekly)."
