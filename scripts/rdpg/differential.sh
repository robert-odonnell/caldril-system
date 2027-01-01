#!/usr/bin/env bash
# The differential gate against the pinned TypeScript Go parser (optionally provisioned).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Check the TypeScript grammar against the TypeScript Go parser" "Runs the grammar and the pinned TypeScript Go parser over every upstream conformance and compiler test and compares acceptance and structure with the recorded result (rdpg/tools/RdpgParserInspector/reference-go). Needs a microsoft/TypeScript checkout at the pinned commit and Go 1.27 or a built tsoracle, which setup.linux does not install; without them it reports UNAVAILABLE and exits 3."
OPTIONS=(
  "--typescript|path|A microsoft/TypeScript checkout at the commit in reference-go/pinned.json."
  "--work|path|Scratch directory for the corpus, the oracle and the results (kept)."
  "--oracle|path|A tsoracle already built from that checkout (default: build one with go into the work directory)."
  "--update|switch|Record this run as the expected result instead of comparing with it."
  "--help|help|Show this help"
)
rl_parse "$@"

tool="$RL_ROOT/components/caldril-rdpg/tools/RdpgParserInspector"
harness="$RL_ROOT/components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck"
if [[ -z "$opt_typescript" || -z "$opt_work" ]]; then
  echo "UNAVAILABLE: --typescript <checkout> and --work <directory> are required."
  echo "rdpg.differential was not run. See $harness/reference-go/README.md."
  exit 3
fi
rl_run dotnet build "$tool" --nologo -v q
command=(node "$harness/reference-go/differential.mjs" --typescript "$opt_typescript" --work "$opt_work" --inspector "$tool/bin/Debug/net10.0/RdpgParserInspector.dll")
[[ -z "$opt_oracle" ]] || command+=(--oracle "$opt_oracle")
[[ -z "$opt_update" ]] || command+=(--update)
rl_run "${command[@]}"
