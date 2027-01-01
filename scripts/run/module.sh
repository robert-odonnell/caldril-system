#!/usr/bin/env bash
# Run a compiled module with the packaged VM (bin/caldril-run or bin/caldril-trace).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Run a compiled module" "Runs a .rmod with bin/caldril-run (or bin/caldril-trace, which also traces every call on stderr), resolving references from bin/std. Build bin/ first (scripts/package/build.sh)."
OPTIONS=(
  "--module|path|The .rmod to run (required)"
  "--tool|enum|caldril-run runs the program; caldril-trace also traces every call (default: caldril-run)|caldril-run caldril-trace"
  "--entry|string|Exported entry to run (default: main)"
  "--module-path|path|Directory holding referenced modules (default: bin/std)"
  "--allow|string[]|Grant: all, or <service>[:<right>[,<right>...]] (services console, fs, clock, args, spawn)"
  "--raw-console|switch|Leave the console in its raw mode"
  "--max-isolates|int|Isolate limit"
  "--max-fibers|int|Fiber limit"
  "--max-queue|int|Queue limit"
  "--max-heap|int|Root heap budget in logical bytes (each child's default quota is an eighth)"
  "--program-args|string[]|An argument for the program, passed after --"
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_module" ]] || rl_die "--module is required (see --help)"
tool="$RL_ROOT/bin/${opt_tool:-caldril-run}"
[[ -x "$tool" ]] || rl_die "'$tool' was not found. Build the packaged toolchain first (scripts/package/build.sh)."

arguments=("$opt_module" --module-path "${opt_module_path:-$RL_ROOT/bin/std}")
[[ -z "$opt_entry" ]] || arguments+=(--entry "$opt_entry")
for grant in "${opt_allow[@]}"; do arguments+=(--allow "$grant"); done
[[ -z "$opt_raw_console" ]] || arguments+=(--raw-console)
[[ -z "$opt_max_isolates" ]] || arguments+=(--max-isolates "$opt_max_isolates")
[[ -z "$opt_max_fibers" ]] || arguments+=(--max-fibers "$opt_max_fibers")
[[ -z "$opt_max_queue" ]] || arguments+=(--max-queue "$opt_max_queue")
[[ -z "$opt_max_heap" ]] || arguments+=(--max-heap "$opt_max_heap")
[[ ${#opt_program_args[@]} -eq 0 ]] || arguments+=(-- "${opt_program_args[@]}")
rl_run "$tool" "${arguments[@]}"
