#!/usr/bin/env bash
# Test the .NET hosting library (components/caldril-vm/hosting/dotnet/Caldril.Hosting.slnx).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the .NET hosting library" "Runs Caldril.Hosting.Tests. The Greeter example drives the packaged caldril-compile and libcaldril_host.so from bin/ (scripts/package/build.sh) and skips when they are absent."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--filter|string|A dotnet test --filter expression, e.g. FullyQualifiedName~ServiceWire"
  "--no-build|switch|Test the existing build without restoring or building"
  "--help|help|Show this help"
)
rl_parse "$@"

command=(dotnet test Caldril.Hosting.slnx --configuration "$(rl_cmake_config "${opt_config:-debug}")")
[[ -z "$opt_no_build" ]] || command+=(--no-build --no-restore)
[[ -z "$opt_filter" ]] || command+=(--filter "$opt_filter")
cd "$RL_ROOT/components/caldril-vm/hosting/dotnet"
rl_run "${command[@]}"
