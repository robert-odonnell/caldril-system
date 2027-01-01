#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the TypeScript checker comparison tools"
OPTIONS=(
  "--help|help|Show this help"
)
rl_parse "$@"
suite="$RL_ROOT/components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck/reference-go/tscheck"
rl_run python3 -B -m unittest discover -s "$suite" -p 'test_*.py'
