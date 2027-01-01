#!/usr/bin/env bash
# Run the cross-project conformance matrix (CrossProjectMatrixTests).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Run the cross-project conformance matrix" "Runs Caldril.TypeScript.Frontend.Tests' CrossProjectMatrixTests: every construct at every position across every project boundary, compared with the same construct in one file and with the recorded baseline (engineering/named-type-information-design.html, section 7). Without --full it runs the slice, one cell per construct, as a change to cross-project code does."
OPTIONS=(
  "--full|switch|Run every cell (the daily tier), not only the slice"
  "--record|switch|Rewrite the baseline and the generated profile tables from the run (implies --full)"
  "--constructs|string|Comma-separated construct ids: run only their cells"
  "--no-build|switch|Test the existing build without restoring or building"
  "--help|help|Show this help"
)
rl_parse "$@"

filter="FullyQualifiedName~CrossProjectMatrixTests.TheSliceMatchesTheBaseline|FullyQualifiedName~CrossProjectMatrixTests.EveryCellHasACaseOrAReason"
if [[ -n "$opt_full" || -n "$opt_record" || -n "$opt_constructs" ]]; then
  filter="FullyQualifiedName~CrossProjectMatrixTests"
  export RILL_TEST_TIER=all
fi
[[ -z "$opt_record" ]] || export RILL_TS_MATRIX_RECORD=1
[[ -z "$opt_constructs" ]] || export RILL_TS_MATRIX_CONSTRUCTS="$opt_constructs"

command=(dotnet test tests/Caldril.TypeScript.Frontend.Tests/Caldril.TypeScript.Frontend.Tests.csproj --filter "$filter")
[[ -z "$opt_no_build" ]] || command+=(--no-build --no-restore)
cd "$RL_ROOT/components/caldril-compiler"
rl_run "${command[@]}"
