#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Inspect a grammar against source files"
OPTIONS=(
  "--grammar|path|Grammar with a lexer block."
  "--corpus|path[]|Source files or directories (repeatable)."
  "--pattern|string[]|Filename patterns (repeatable)."
  "--root|path|Common root for stable source identities."
  "--summary|switch|Retain counters and diagnostics without source or trees."
  "--strict|switch|Exit 1 when the run records findings; by default findings are data and the command succeeds."
  "--out|path|Output JSONL file."
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_grammar" && ${#opt_corpus[@]} -gt 0 ]] || rl_die "--grammar and --corpus are required"
command=(dotnet run --project "$RL_ROOT/components/caldril-rdpg/tools/RdpgParserInspector" -- --grammar "$opt_grammar")
# The inspector compiles this C# file. Only use the repository's own lexer.
compiler="$RL_ROOT/components/caldril-compiler"
if [[ "$opt_grammar" -ef "$compiler/grammar/TypeScript.ebnf" ]]; then
  command+=(--lexer-partial "$compiler/src/csharp/Caldril.TypeScript.Frontend/Syntax/TypeScriptLexer.TokenRules.cs")
fi
for pattern in "${opt_pattern[@]}"; do command+=(--pattern "$pattern"); done
[[ -z "$opt_root" ]] || command+=(--root "$opt_root")
[[ -z "$opt_out" ]] || command+=(--out "$opt_out")
[[ -z "$opt_summary" ]] || command+=(--summary)
command+=("${opt_corpus[@]}")
# The inspector exits 1 when it records parse failures. Those are the run's
# findings, not a failure of the command, unless --strict asks for that.
status=0
rl_run "${command[@]}" || status=$?
if [[ $status -eq 1 && -z "$opt_strict" ]]; then
  echo "Parse failures recorded in the output (findings, not an error)."
  status=0
fi
exit "$status"
