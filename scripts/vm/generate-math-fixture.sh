#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Regenerate the f64 math fixture" "Record math and number formatting with a native VM build."
OPTIONS=(
  "--build|path|Directory containing rill_generate_math_fixture (default: native Debug)"
  "--output|path|Where to write the fixture (default: components/caldril-vm/tests/portable/fixtures/f64-math.bin)"
  "--help|help|Show this help"
)
rl_parse "$@"

vm="$RL_ROOT/components/caldril-vm"
build="${opt_build:-$vm/out/build/$(rl_default_preset)/Debug}"
generator="$build/rill_generate_math_fixture"
[[ -x "$generator" ]] || rl_die "Missing $generator. Run rl run vm.build --target rill_generate_math_fixture."
rl_run "$generator" "${opt_output:-$vm/tests/portable/fixtures/f64-math.bin}"
