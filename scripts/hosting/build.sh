#!/usr/bin/env bash
# Build the .NET hosting library (components/caldril-vm/hosting/dotnet/Caldril.Hosting.slnx).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build the .NET hosting library" "Restores and builds Caldril.Hosting, its tests and the Greeter example host."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--help|help|Show this help"
)
rl_parse "$@"

cd "$RL_ROOT/components/caldril-vm/hosting/dotnet"
rl_run dotnet restore Caldril.Hosting.slnx
rl_run dotnet build Caldril.Hosting.slnx --configuration "$(rl_cmake_config "${opt_config:-debug}")" --no-restore
