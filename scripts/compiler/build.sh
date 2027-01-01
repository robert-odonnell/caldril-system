#!/usr/bin/env bash
# Build the compiler solution (components/caldril-compiler/Caldril.Compiler.slnx).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the compiler" "Restores and builds components/caldril-compiler/Caldril.Compiler.slnx: caldril-compile, caldril-index, the libraries and their tests. With --project, builds that one project and what it references (rl run dev.build is the incremental way to refresh bin/)."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--project|string|Build only this project, by name (Caldril.Compiler.Tests, Caldril.TypeScript.Frontend, caldril-compile...) and what it references"
  "--help|help|Show this help"
)
rl_parse "$@"

configuration="$(rl_cmake_config "${opt_config:-debug}")"
cd "$RL_ROOT/components/caldril-compiler"
if [[ -n "$opt_project" ]]; then
  mapfile -t found < <(find . \( -name bin -o -name obj \) -prune -o -name "$opt_project.csproj" -print | sort)
  [[ ${#found[@]} -gt 0 ]] || rl_die "no project named '$opt_project' under compiler/ (a name is a .csproj file name without the extension)"
  [[ ${#found[@]} -eq 1 ]] || rl_die "'$opt_project' names ${#found[@]} projects under compiler/: ${found[*]}"
  rl_run dotnet build "${found[0]}" --configuration "$configuration"
  exit 0
fi
rl_run dotnet restore Caldril.Compiler.slnx
rl_run dotnet build Caldril.Compiler.slnx --configuration "$configuration" --no-restore
