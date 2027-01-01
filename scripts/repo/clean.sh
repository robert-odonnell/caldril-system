#!/usr/bin/env bash
# Delete build output.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Delete build output" "Deletes components/caldril-vm/out (vm), the Emscripten build and bin/wasm (wasm), the .NET projects' bin and obj (dotnet), bin/ (bin), and .scratch and .tmp (scratch). Every path is ignored by git."
OPTIONS=(
  "--scope|enum[]|What to delete (default: all)|vm wasm dotnet bin scratch all"
  "--help|help|Show this help"
)
rl_parse "$@"

scopes=("${opt_scope[@]}")
[[ ${#scopes[@]} -gt 0 ]] || scopes=(all)
wants() {
  local scope
  for scope in "${scopes[@]}"; do [[ "$scope" == "all" || "$scope" == "$1" ]] && return 0; done
  return 1
}

targets=()
wants vm && targets+=("$RL_ROOT/components/caldril-vm/out")
wants wasm && targets+=("$RL_ROOT/components/caldril-vm/out/build/emscripten" "$RL_ROOT/bin/wasm")
wants bin && targets+=("$RL_ROOT/bin")
wants scratch && targets+=("$RL_ROOT/.scratch" "$RL_ROOT/.tmp")
if wants dotnet; then
  while IFS= read -r -d '' project; do
    directory="$(dirname "$project")"
    targets+=("$directory/bin" "$directory/obj")
  done < <(find "$RL_ROOT/components/caldril-compiler" "$RL_ROOT/components/caldril-rdpg" "$RL_ROOT/components/caldril-shapes" "$RL_ROOT/components/caldril-contracts" "$RL_ROOT/components/caldril-vm/hosting" -name '*.csproj' -print0)
fi

for target in "${targets[@]}"; do
  [[ -e "$target" ]] && rl_run rm -rf "$target"
done
echo "Clean."
