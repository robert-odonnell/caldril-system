#!/usr/bin/env bash
# Build the VM with a CMake preset (components/caldril-vm/CMakePresets.json).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the VM" "Configures components/caldril-vm/ with a CMake preset and builds it (default: every target)."
OPTIONS=(
  "--preset|enum|CMake configure preset (default: linux-gcc on Linux)|windows-msvc linux-gcc linux-gcc-asan"
  "--config|enum|Build configuration (default: debug)|debug release relwithdebinfo"
  "--target|string[]|Build only this target (caldril-disassemble, caldril-run, caldril-trace, caldril-debug, caldril_host, ...)"
  "--tools|switch|Build only the tools that the compiler's tests run"
  "--clean|switch|Reconfigure from scratch and rebuild everything"
  "--help|help|Show this help"
)
arguments=("$@")
rl_parse "$@"

preset="${opt_preset:-$(rl_default_preset)}"
config="${opt_config:-debug}"
[[ "$preset" != "windows-msvc" ]] || rl_die "the windows-msvc preset needs Windows and Visual C++; run scripts/vm/build.ps1 there"

cd "$RL_ROOT/components/caldril-vm"
configure=(cmake --preset "$preset")
[[ -z "$opt_clean" ]] || configure+=(--fresh)
rl_run "${configure[@]}"

if [[ "$config" == "relwithdebinfo" ]]; then
  build=(cmake --build "out/build/$preset" --config RelWithDebInfo)
else
  build=(cmake --build --preset "$preset-$config")
fi
[[ -z "$opt_tools" ]] || opt_target+=(caldril-run caldril-trace caldril-debug caldril-disassemble caldril_host rill_host_conformance rill_package_native_probe)
[[ ${#opt_target[@]} -eq 0 ]] || build+=(--target "${opt_target[@]}")
[[ -z "$opt_clean" ]] || build+=(--clean-first)
# A few files are quick; more than that takes the machine-wide lock.
pending=all
[[ -n "$opt_clean" ]] || pending="$("${build[@]}" -- -n 2>/dev/null | grep -c '^\[' || true)"
[[ "$pending" != all && "$pending" -le 12 ]] || rl_heavy "a VM build ($preset $config, $pending steps)" "${arguments[@]}"
rl_run "${build[@]}"
