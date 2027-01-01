#!/usr/bin/env bash
# Pack the .NET hosting library with the native caldril_host (components/caldril-vm/hosting/dotnet/Caldril.Hosting).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Pack the .NET hosting library" "Packs Caldril.Hosting as a NuGet package carrying the caldril_host in bin/ (package.build) under runtimes/<rid>/native, versioned <Host ABI major.minor>.<patch>-g<caldril-vm commit>; refuses a modified caldril-vm tree."
OPTIONS=(
  "--output|path|Directory for the .nupkg (default: .scratch/hosting/package)"
  "--help|help|Show this help"
)
rl_parse "$@"

output="${opt_output:-$RL_ROOT/.scratch/hosting/package}"
cd "$RL_ROOT/components/caldril-vm/hosting/dotnet"
rl_run dotnet pack Caldril.Hosting/Caldril.Hosting.csproj --configuration Release --output "$output"
