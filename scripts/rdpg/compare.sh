#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Compare TypeScript parse trees and export the compiler AST"
OPTIONS=(
  "--input-file|path|Full inspection JSONL input."
  "--root|path|Source root for hash-checked summary reattachment"
  "--strict|switch|Exit 1 when the run records findings; by default findings are data and the command succeeds."
  "--out|path|Compacted reference and elaboration JSONL output."
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_input_file" && -n "$opt_out" ]] || rl_die "--input-file and --out are required"
reference="$RL_ROOT/components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck/reference"
rl_run npm ci --prefix "$reference"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
comparison=(node "$reference/compare.mjs" "$opt_input_file" "$scratch/compared.jsonl")
[[ -z "$opt_root" ]] || comparison+=(--root "$opt_root")
reference_status=0
rl_run "${comparison[@]}" || reference_status=$?
[[ $reference_status -le 1 ]] || exit "$reference_status"
status=0
rl_run dotnet run --project "$RL_ROOT/components/caldril-compiler/src/csharp/tools/RdpgParserInspector.TypeScript" -- "$scratch/compared.jsonl" "$scratch/elaborated.jsonl" || status=$?
[[ $status -le 1 ]] || exit "$status"
rl_run node "$reference/compact.mjs" "$scratch/elaborated.jsonl" "$opt_out"
[[ $reference_status -le $status ]] || status=$reference_status
# Exit 1 from either stage means discrepancies or elaboration diagnostics were
# recorded: the run's findings, not a failure, unless --strict asks for that.
if [[ $status -eq 1 && -z "$opt_strict" ]]; then
  echo "Findings recorded in $opt_out (discrepancies or elaboration diagnostics; not an error)."
  status=0
fi
exit "$status"
