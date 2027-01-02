#!/usr/bin/env bash
# Run every generated program, the HIL and VM tests and the front-end suite (scripts/full/test.mjs).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Run the full test run" "Builds bin/, the VM's Release tools and the compiler, then runs every program that is compared with Node, the HIL and VM tests and the compiler's front-end suite, and prints one table of Pass and Fail. Tests that already passed on the same inputs run again. Takes the machine-wide lock on heavy work."
OPTIONS=(
  "--count|int|Only so many programs, selected from every form (default: every program)"
  "--compiler-options|string|Options of caldril-compile for the programs, in one text, e.g. --level 4 --called-only; the test suites compile with their own"
  "--out|path|Where to write the logs and answers (default: a temporary directory)"
  "--cores|int|How many processors to use (default: half of them)"
  "--no-build|switch|Test the existing builds"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_require node "Install Node 24 (scripts/setup/linux.sh)."
rl_heavy "the full test run (full.test)" "$@"
rl_cores "$opt_cores"

if [[ -z "$opt_no_build" ]]; then
  export CMAKE_BUILD_PARALLEL_LEVEL="$rl_core_count" MSBUILDDISABLENODEREUSE=1
  rl_run bash "$RL_ROOT/scripts/package/build.sh" --config release
  rl_run bash "$RL_ROOT/scripts/vm/build.sh" --config release --tools
  rl_run bash "$RL_ROOT/scripts/compiler/build.sh" --config release
fi
command=(node "$RL_ROOT/scripts/full/test.mjs" --cores "$rl_core_count")
[[ -z "$opt_count" ]] || command+=(--count "$opt_count")
[[ -z "$opt_out" ]] || command+=(--out "$opt_out")
[[ -z "$opt_compiler_options" ]] || command+=("--compiler-options=$opt_compiler_options")
rl_run "${command[@]}"
