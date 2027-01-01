#!/usr/bin/env bash
# The index-free contract projection of RMOD modules (C2 step H4; components/caldril-compiler/src/csharp/tools/Caldril.ModuleGuard).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Project or compare module contracts" "Prints a module's index-free contract projection (--module), or compares the projections of two modules or two directories (--before, --after), naming each difference by its JSON path. Fails when any pair differs (spec CMP-CONFORM-011)."
OPTIONS=(
  "--module|path|Print this module's projection"
  "--before|path|The old module, or a directory of modules or of guard observations"
  "--after|path|The new module or directory, named the same way"
  "--json|path|Also write the comparison as JSON to this file"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require dotnet "Install the .NET SDK (scripts/setup/linux.sh)."
if [[ -n "$opt_module" ]]; then
  [[ -z "$opt_before$opt_after$opt_json" ]] || rl_die "--module takes no other option"
  arguments=(project "$(realpath "$opt_module")")
else
  [[ -n "$opt_before" && -n "$opt_after" ]] || rl_die "give --module, or --before and --after (see --help)"
  arguments=(compare "$(realpath "$opt_before")" "$(realpath "$opt_after")")
  [[ -z "$opt_json" ]] || arguments+=(--json "$(realpath -m "$opt_json")")
fi
rl_run_in "$RL_ROOT/components/caldril-compiler" dotnet run --project src/csharp/tools/Caldril.ModuleGuard -- "${arguments[@]}"
