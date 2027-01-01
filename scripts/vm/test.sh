#!/usr/bin/env bash
# Build the VM and run its CTest suites.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the VM" "Builds components/caldril-vm/ with a CMake preset, then runs CTest (native-runtime, runtime-smoke, host-services, host-natives, host-abi-conformance, host-abi-faults, portable-math, loader-fuzz, interp-fuzz, caldril-run-usage)."
OPTIONS=(
  "--preset|enum|CMake configure preset (default: linux-gcc on Linux)|windows-msvc linux-gcc linux-gcc-asan"
  "--config|enum|Build configuration (default: debug)|debug release"
  "--filter|string|Run only tests whose name matches this regular expression (ctest -R)"
  "--no-build|switch|Run the tests of the existing build without building"
  "--help|help|Show this help"
)
rl_parse "$@"

preset="${opt_preset:-$(rl_default_preset)}"
config="${opt_config:-debug}"
[[ "$preset" != "windows-msvc" ]] || rl_die "the windows-msvc preset needs Windows and Visual C++; run scripts/vm/test.ps1 there"

if [[ -z "$opt_no_build" ]]; then
  rl_run bash "$RL_ROOT/scripts/vm/build.sh" --preset "$preset" --config "$config"
fi

cd "$RL_ROOT/components/caldril-vm"
test=(ctest --preset "$preset-$config")
[[ -z "$opt_filter" ]] || test+=(-R "$opt_filter")
rl_run "${test[@]}"
