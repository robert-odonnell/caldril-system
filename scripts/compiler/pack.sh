#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Pack the .NET compiler libraries" "Packs the compiler and its pinned Caldril.Shapes and Rdpg.Runtime into bin/sdk/nuget. Use the matching bin/std from package.build at runtime."
OPTIONS=(
  "--output|path|Directory for the .nupkg files (default: bin/sdk/nuget)"
  "--help|help|Show this help"
)
rl_parse "$@"

arguments=(eng/PackCompiler.proj)
if [[ -n "$opt_output" ]]; then
  arguments+=("-p:PackageOutputPath=$(realpath -m -- "$opt_output")")
fi
cd "$RL_ROOT/components/caldril-compiler"
rl_run dotnet msbuild "${arguments[@]}"
