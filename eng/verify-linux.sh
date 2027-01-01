#!/usr/bin/env bash
# Run the intrinsic table check, the GCC 15 and .NET tests, the packaged
# build and the example gate. The example gate requires PowerShell 7.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $# -gt 0 ]]; then
  case "$1" in
    -h|--help) sed -n '2,3p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "error: unknown argument '$1'" >&2; exit 2 ;;
  esac
fi

command -v pwsh >/dev/null 2>&1 || { echo "error: PowerShell 7 (pwsh) is required (scripts/setup/linux.sh)." >&2; exit 1; }

step() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

step dotnet run "$root/scripts/intrinsics/generate.cs" -- --root "$root" --check
step bash "$root/eng/build-linux.sh"
step bash "$root/eng/test-linux.sh"
step pwsh -NoProfile -File "$root/eng/test-examples.ps1"
step bash "$root/eng/test-host-sdk.sh"
step bash "$root/scripts/sdk/test.sh"

echo "Linux build, test, packaging, and example gate passed (test tier: everyday and weekly)."
