#!/usr/bin/env bash
# Validate scripts/registry.json against the schema and the scripts it lists.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Validate the script registry" "Checks scripts/registry.json with rl validate and caldril-system's conventions: the schema, unique ids, that every file exists, each .ps1's parameters (PowerShell AST) and each .sh's flags, and that .sh files are executable with LF endings. Runs scripts/repo/validate-registry.ps1 under PowerShell 7, whose parser the .ps1 check needs."
OPTIONS=(
  "--registry|path|The registry to validate (default: scripts/registry.json)"
  "--strict|switch|Fail on scripts tagged pending whose files are still missing"
  "--help|help|Show this help"
)
rl_parse "$@"

rl_require pwsh "Install PowerShell 7 (scripts/setup/linux.sh)."
rl_require rl "Install rl from Cloud-Disruptor/caldril-launcher (scripts/setup/linux.sh says how)."
command=(pwsh -NoProfile -File "$RL_ROOT/scripts/repo/validate-registry.ps1")
[[ -z "$opt_registry" ]] || command+=(-Registry "$opt_registry")
[[ -z "$opt_strict" ]] || command+=(-Strict)
rl_run "${command[@]}"
