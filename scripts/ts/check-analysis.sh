#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Compare caldril-index output with the pinned TypeScript compiler"
OPTIONS=(
  "--upstream|path|Pinned TypeScript checkout"
  "--tsc|path|Native tsc built from that checkout"
  "--index-tool|path|Path to caldril-index.dll (default: compiler Debug build)"
  "--help|help|Show this help"
)
rl_parse "$@"
[[ -n "$opt_upstream" && -n "$opt_tsc" ]] || rl_die "--upstream and --tsc are required"
tools="$RL_ROOT/components/caldril-compiler/src/csharp/tools"
rl_run node "$tools/TypeScriptGrammarCheck/reference-go/check-analysis.mjs" \
  "$opt_upstream" "$opt_tsc" "${opt_index_tool:-$tools/caldril-index/bin/Debug/net10.0/caldril-index.dll}"
