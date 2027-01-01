#!/usr/bin/env bash
# Recompile the loader fuzzer's checked-in seed modules (engineering/vm-loader-hardening.html).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Recompile the loader fuzzer's seeds" "Compiles standalone TypeScript loader seeds and mutator programs with the packaged caldril-compile (package.build). The mutator programs come from the TypeScript frontend tests. The seeds compiled from Caldril are kept as they are."
OPTIONS=(
  "--compiler|path|The compiler to use (default: bin/caldril-compile; its std directory supplies the runtime library)"
  "--help|help|Show this help"
)
rl_parse "$@"

compiler="${opt_compiler:-$RL_ROOT/bin/caldril-compile}"
[[ -x "$compiler" ]] || rl_die "the compiler '$compiler' was not found; run scripts/package/build.sh (rl run package.build) first"
std="$(dirname "$compiler")/std"
[[ -f "$std/Caldril.TypeScript.Runtime.rhil" ]] || rl_die "'$std/Caldril.TypeScript.Runtime.rhil' was not found beside the compiler"

seeds="$RL_ROOT/components/caldril-vm/tests/fuzz/seeds"
src="$seeds/src"
# tiny, objects and library, and Std and Prelude in lib, were compiled from Caldril, which this caldril-compile does not
# read. They keep the opcodes and metadata that only Caldril's compiler emitted in the fuzzers' reach.
mkdir -p "$seeds/lib"
rl_run "$compiler" compile --level 4 "$src/shapes/Shapes.rproj" --output "$seeds/Shapes.rmod"
rl_run "$compiler" compile --level 4 "$src/tasks/Tasks.rproj" --output "$seeds/Tasks.rmod"

# Only the linked image belongs in the loader corpus.
units="$(mktemp --suffix=.rhil)"
trap 'rm -f "$units"' EXIT
rl_run "$compiler" compile --level 4 "$src/units/Units.rproj" --output "$units"
rl_run "$compiler" compile --level 4 "$src/app/App.rproj" -r "$units" --output "$seeds/App.rmod"

# Build the interpreter-directed mutator's programs from TypeScript frontend test programs. Those named in
# lower case were compiled from Caldril examples and VM proofs (isolates, records), and are kept.
# The loader-fuzz CTest pass does not read this directory.
programs="$seeds/programs"
mkdir -p "$programs"
for project in matrix/Matrix state-machine/StateMachine dynamic-programming/DynamicProgramming big-decimal/BigDecimal; do
  rl_run "$compiler" compile --level 4 "$RL_ROOT/components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Programs/$project.rproj" \
    --output "$programs/$(basename "$project").rmod"
done

ls -l "$seeds"/*.rmod "$seeds"/lib/*.rmod "$programs"/*.rmod
