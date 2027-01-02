#!/usr/bin/env bash
# Compare generated programs with Node (components/caldril-compiler/tests/node-programs).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Compare generated programs with Node" "Generates TypeScript programs, compiles and runs them and compares what each prints with what it prints on Node, then prints Pass and Fail for each set. The compiler is the one of this checkout; the host and the runtime library come from bin/ (rl run package.build or dev.build). Takes the machine-wide lock on heavy work, except with --only."
OPTIONS=(
  "--all|switch|Every program, not a selection from every form"
  "--count|int|How many programs to select (default: 6000)"
  "--sets|string|Comma-separated sets of programs (default: every set but joins-next)"
  "--only|string|Only the programs whose id begins with this, e.g. closures/undefTyped"
  "--compiler-options|string|Options of caldril-compile for the programs, in one text, e.g. --level 4 --called-only"
  "--level|enum|The level to compile at (default: 3)|2 3 4"
  "--bin-path|path|The toolchain whose host and runtime library to use (default: bin)"
  "--out|path|Where to write the programs and the answers (default: a temporary directory)"
  "--against|path|The answers.jsonl of an earlier run: list what matched Node then and does not now"
  "--cores|int|How many processors to use (default: half of them)"
  "--no-build|switch|Use the existing build of the compiler"
  "--help|help|Show this help"
)
rl_parse "$@"
rl_require node "Install Node 24 (scripts/setup/linux.sh)."
[[ -n "$opt_only" ]] || rl_heavy "programs compared with Node (programs.test)" "$@"
rl_cores "$opt_cores"

compiler="$RL_ROOT/components/caldril-compiler"
bin="$(realpath -m "${opt_bin_path:-$RL_ROOT/bin}")"
[[ -f "$bin/std/Caldril.TypeScript.Runtime.rhil" ]] || rl_die "$bin has no toolchain. Build it with: rl run package.build"
[[ -n "$opt_no_build" ]] || rl_run dotnet build "$compiler/tests/Caldril.Hil.Combine" --configuration Release -nodeReuse:false --verbosity quiet

command=(node "$compiler/tests/node-programs/run.mjs" --bin "$bin" --at-once "$rl_core_count")
[[ -z "$opt_all" ]] || command+=(--all)
for name in count sets only level out against; do
  value="opt_$name"
  [[ -z "${!value}" ]] || command+=("--$name" "${!value}")
done
[[ -z "$opt_compiler_options" ]] || command+=("--compiler-options=$opt_compiler_options")
rl_run "${command[@]}"
