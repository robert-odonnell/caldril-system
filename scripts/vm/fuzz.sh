#!/usr/bin/env bash
# Run the module loader's mutation fuzzer (engineering/vm-loader-hardening.html).
set -euo pipefail
ulimit -c 0
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Fuzz the module loader" "Builds rill_vm_loader_fuzz with a CMake preset and runs it: seeded, deterministic mutations of real modules through the Host ABI. Every mutant must be refused with a reason, or verified and run under an instruction budget without a host-level failure."
OPTIONS=(
  "--preset|enum|CMake configure preset (default: linux-gcc on Linux; linux-gcc-asan is the sanitizer build)|windows-msvc linux-gcc linux-gcc-asan"
  "--config|enum|Build configuration (default: debug, which keeps the runtime's assertions)|debug release"
  "--seed|int|The generator's seed (default: 1)"
  "--iterations|int|Mutants to run (default: 100000)"
  "--first|int|The first iteration (default: 0)"
  "--sweep|int|First, for every seed of at most this many bytes: each byte set to each of a few values, and the module cut at every length (default: 1500)"
  "--budget|int|Instructions a verified mutant may run (default: 20000)"
  "--seeds|path[]|A directory of seed modules; their references are found in its lib directory, in <seed>.refs beside a seed, or in --lib (default: components/caldril-vm/tests/fuzz/seeds)"
  "--lib|path[]|A directory of libraries, named after their module (Std.rmod)"
  "--max-seed-bytes|int|Leave out seeds larger than this, their libraries included"
  "--allow-stale-seeds|switch|Leave out seeds this VM refuses instead of failing"
  "--output|path|Where a failing mutant is written (default: artifacts/vm-fuzz)"
  "--replay|int|Run this iteration alone, verbosely"
  "--run|path|Judge one module from a file, such as a failure's mutant"
  "--progress|int|Print a line every this many cases"
  "--mutator|enum|loader (default): bytes of any section; interp: code only, guided by the seed's frame tables and its own run, so that most mutants verify and execute|loader interp"
  "--drop|string|With --replay: leave out these mutations or patches (i,j,...), as a campaign's replay command does"
  "--time-limit|int|Start no iteration after this many seconds"
  "--no-build|switch|Run the existing build without building"
  "--help|help|Show this help"
)
rl_parse "$@"

preset="${opt_preset:-$(rl_default_preset)}"
config="${opt_config:-debug}"
[[ "$preset" != "windows-msvc" ]] || rl_die "the windows-msvc preset needs Windows and Visual C++; run scripts/vm/fuzz.ps1 there"

if [[ -z "$opt_no_build" ]]; then
  rl_run bash "$RL_ROOT/scripts/vm/build.sh" --preset "$preset" --config "$config" --target rill_vm_loader_fuzz
fi

output="${opt_output:-$RL_ROOT/artifacts/vm-fuzz}"
mkdir -p "$output"
command=("$RL_ROOT/components/caldril-vm/out/build/$preset/$(rl_cmake_config "$config")/rill_vm_loader_fuzz")
if [[ ${#opt_seeds[@]} -eq 0 ]]; then
  command+=(--seeds "$RL_ROOT/components/caldril-vm/tests/fuzz/seeds")
else
  for directory in "${opt_seeds[@]}"; do command+=(--seeds "$directory"); done
fi
for directory in "${opt_lib[@]}"; do command+=(--lib "$directory"); done
command+=(--seed "${opt_seed:-1}" --iterations "${opt_iterations:-100000}" --sweep "${opt_sweep:-1500}" --output "$output")
[[ -z "$opt_first" ]] || command+=(--first "$opt_first")
[[ -z "$opt_budget" ]] || command+=(--budget "$opt_budget")
[[ -z "$opt_max_seed_bytes" ]] || command+=(--max-seed-bytes "$opt_max_seed_bytes")
[[ -z "$opt_allow_stale_seeds" ]] || command+=(--allow-stale-seeds)
[[ -z "$opt_replay" ]] || command+=(--replay "$opt_replay")
[[ -z "$opt_run" ]] || command+=(--run "$opt_run")
[[ -z "$opt_progress" ]] || command+=(--progress "$opt_progress")
[[ -z "$opt_mutator" ]] || command+=(--mutator "$opt_mutator")
[[ -z "$opt_drop" ]] || command+=(--drop "$opt_drop")
[[ -z "$opt_time_limit" ]] || command+=(--time-limit "$opt_time_limit")

# The sanitizers' options, as the preset's CTest runs set them
# (components/caldril-vm/CMakePresets.json): leaks are findings, and the first report ends the run.
if [[ "$preset" == "linux-gcc-asan" ]]; then
  export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1:check_initialization_order=1}"
  export UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}"
fi
rl_run "${command[@]}"
