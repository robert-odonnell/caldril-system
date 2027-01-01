#!/usr/bin/env bash
# Compile a TypeScript source, or a project, with caldril-compile.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Compile a source or project with caldril-compile" "Compiles the input with bin/caldril-compile when packaged and uses dotnet run from source otherwise."
OPTIONS=(
  "--source|path|A .ts source, or a .rproj project (required)"
  "--level|enum|TypeScript level (default: 4)|2 3 4"
  "--output|path|Output .rmod (default: beside the input)"
  "--reference|path[]|A prebuilt RMOD reference"
  "--lang|enum|Frontend (default: from the source file's extension)|ts typescript"
  "--error-limit|int|Per-stage diagnostic error limit"
  "--source-root|path|The root a TypeScript entry file's relative imports stay in"
  "--help|help|Show this help"
)
rl_parse "$@"

[[ -n "$opt_source" ]] || rl_die "--source is required (see --help)"
arguments=(compile "$opt_source" --level "${opt_level:-4}")
[[ -z "$opt_output" ]] || arguments+=(--output "$opt_output")
for reference in "${opt_reference[@]}"; do arguments+=(--reference "$reference"); done
[[ -z "$opt_lang" ]] || arguments+=(--lang "$opt_lang")
[[ -z "$opt_error_limit" ]] || arguments+=(--error-limit "$opt_error_limit")
[[ -z "$opt_source_root" ]] || arguments+=(--source-root "$opt_source_root")

if [[ -x "$RL_ROOT/bin/caldril-compile" ]]; then
  rl_run "$RL_ROOT/bin/caldril-compile" "${arguments[@]}"
else
  rl_run dotnet run --project "$RL_ROOT/components/caldril-compiler/src/csharp/tools/caldril-compile/caldril-compile.csproj" -- "${arguments[@]}"
fi
