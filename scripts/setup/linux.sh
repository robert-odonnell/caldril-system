#!/usr/bin/env bash
# Install the Linux toolchain (Ubuntu 24.04), or check it with --check.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Install the Linux toolchain" "Installs what is missing, idempotently, on Ubuntu 24.04: GCC 15 (ubuntu-toolchain-r/test PPA), CMake, Ninja and the build essentials from apt; PowerShell 7 from Microsoft's apt feed; Node 24 from NodeSource; the .NET 10 SDK that components/caldril-compiler/global.json accepts (dotnet-install.sh, into /usr/share/dotnet) with the wasm-tools workload, which carries Emscripten 3.1.56. Uses sudo when not run as root."
OPTIONS=(
  "--check|switch|Only report what is installed and what is missing; change nothing"
  "--skip-dotnet|switch|Leave the .NET SDK alone (for example when actions/setup-dotnet installed it); the workload is still checked"
  "--help|help|Show this help"
)
rl_parse "$@"

[[ "$(uname -s)" == "Linux" ]] || rl_die "this installs the Linux toolchain"
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  [[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]] ||
    echo "warning: written for Ubuntu 24.04, not ${PRETTY_NAME:-this system}" >&2
fi

sudo=()
[[ "$(id -u)" -eq 0 ]] || sudo=(sudo)
missing=()

note() { printf '  %-28s %s\n' "$1" "$2"; }

apt_packages=(build-essential gcc-15 g++-15 ninja-build cmake zlib1g-dev git curl ca-certificates python3 unzip xz-utils wget gnupg lsb-release)
apt_missing=()
compiler_missing=""
for package in "${apt_packages[@]}"; do
  if ! dpkg-query -W -f='${Status}' "$package" 2>/dev/null | grep -q "install ok installed"; then
    apt_missing+=("$package")
    case "$package" in gcc-15|g++-15) compiler_missing=1 ;; esac
  fi
done

echo "Linux toolchain:"
if [[ ${#apt_missing[@]} -eq 0 ]]; then
  note "apt packages" "installed ($(g++-15 --version | head -1))"
else
  note "apt packages" "missing: ${apt_missing[*]}"
  missing+=(apt)
fi

have_pwsh=""
if command -v pwsh >/dev/null 2>&1; then
  have_pwsh=1
  note "PowerShell" "$(pwsh --version)"
else
  note "PowerShell" "missing"
  missing+=(pwsh)
fi

have_node=""
if command -v node >/dev/null 2>&1 && [[ "$(node --version)" == v24.* ]]; then
  have_node=1
  note "Node" "$(node --version) (V8 $(node -p process.versions.v8))"
else
  note "Node" "missing or not 24 ($(node --version 2>/dev/null || echo none))"
  missing+=(node)
fi

# rl, the script launcher, is built from its own repository; setup cannot fetch a private one.
have_rl=""
if command -v rl >/dev/null 2>&1; then
  have_rl=1
  note "rl" "$(rl --version)"
else
  note "rl" "missing (clone robert-odonnell/roberts-launcher, run scripts/launcher/install.sh --add-to-path)"
  missing+=(rl)
fi

# components/caldril-compiler/global.json pins 10.0.301 with rollForward latestFeature: any
# 10.0 SDK in feature band 300 or later.
dotnet_sdk_ok() {
  command -v dotnet >/dev/null 2>&1 || return 1
  (cd "$RL_ROOT/components/caldril-compiler" && dotnet --version >/dev/null 2>&1)
}
have_dotnet=""
if dotnet_sdk_ok; then
  have_dotnet=1
  note ".NET SDK" "$(cd "$RL_ROOT/components/caldril-compiler" && dotnet --version)"
else
  note ".NET SDK" "missing, or none that components/caldril-compiler/global.json accepts"
  [[ -n "$opt_skip_dotnet" ]] || missing+=(dotnet)
fi

have_workload=""
if [[ -n "$have_dotnet" ]] && (cd "$RL_ROOT/components/caldril-compiler" && dotnet workload list 2>/dev/null) | grep -qE '^\s*wasm-tools\s'; then
  have_workload=1
  dotnet_root="$(dirname "$(readlink -f "$(command -v dotnet)")")"
  emscripten="$(find "$dotnet_root/packs" -maxdepth 1 -name 'Microsoft.NET.Runtime.Emscripten.*.Sdk.linux-x64' -printf '%f\n' 2>/dev/null |
    sed -E 's/^Microsoft\.NET\.Runtime\.Emscripten\.([0-9.]+)\.Sdk\.linux-x64$/\1/' | sort -V | tail -1)"
  note "wasm-tools workload" "installed (Emscripten ${emscripten:-not found})"
else
  note "wasm-tools workload" "missing"
  missing+=(workload)
fi

if [[ ${#missing[@]} -eq 0 ]]; then
  echo "Everything is installed."
  exit 0
fi
if [[ -n "$opt_check" ]]; then
  echo "Missing: ${missing[*]}" >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt_updated=""
apt_update() {
  [[ -n "$apt_updated" ]] || { rl_run "${sudo[@]}" apt-get update -q; apt_updated=1; }
}

if [[ ${#apt_missing[@]} -gt 0 ]]; then
  apt_update
  # Noble needs the toolchain PPA for GCC 15. Reuse an existing apt source.
  if [[ "${VERSION_CODENAME:-}" == noble && -n "$compiler_missing" ]] &&
     ! (apt-cache show gcc-15 && apt-cache show g++-15) >/dev/null 2>&1; then
    rl_run "${sudo[@]}" apt-get install -y -q software-properties-common
    rl_run "${sudo[@]}" add-apt-repository -y --no-update ppa:ubuntu-toolchain-r/test
    apt_updated=""
    apt_update
  fi
  rl_run "${sudo[@]}" apt-get install -y -q "${apt_missing[@]}"
fi

if [[ -z "$have_pwsh" ]]; then
  # Microsoft's package feed for this Ubuntu release carries PowerShell 7.
  feed="$(mktemp -d)"
  rl_run wget -q "https://packages.microsoft.com/config/ubuntu/$(lsb_release -rs)/packages-microsoft-prod.deb" -O "$feed/packages-microsoft-prod.deb"
  rl_run "${sudo[@]}" dpkg -i "$feed/packages-microsoft-prod.deb"
  rm -rf "$feed"
  apt_updated=""
  apt_update
  rl_run "${sudo[@]}" apt-get install -y -q powershell
fi

if [[ -z "$have_node" ]]; then
  setup="$(mktemp)"
  rl_run curl -fsSL https://deb.nodesource.com/setup_24.x -o "$setup"
  rl_run "${sudo[@]}" bash "$setup"
  rm -f "$setup"
  rl_run "${sudo[@]}" apt-get install -y -q nodejs
fi

if [[ -z "$have_dotnet" && -z "$opt_skip_dotnet" ]]; then
  # Microsoft's installer rather than Ubuntu's dotnet packages: Ubuntu's
  # source-built SDK does not offer the wasm-tools workload.
  installer="$(mktemp)"
  rl_run curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$installer"
  rl_run "${sudo[@]}" bash "$installer" --channel 10.0 --install-dir /usr/share/dotnet
  rm -f "$installer"
  rl_run "${sudo[@]}" ln -sf /usr/share/dotnet/dotnet /usr/local/bin/dotnet
  dotnet_sdk_ok || rl_die "the installed .NET SDK does not satisfy components/caldril-compiler/global.json"
fi

if [[ -z "$have_workload" ]]; then
  dotnet_root="$(dirname "$(readlink -f "$(command -v dotnet)")")"
  if [[ -w "$dotnet_root" ]]; then
    (cd "$RL_ROOT/components/caldril-compiler" && rl_run dotnet workload install wasm-tools)
  else
    (cd "$RL_ROOT/components/caldril-compiler" && rl_run "${sudo[@]}" env "DOTNET_ROOT=$dotnet_root" "$(command -v dotnet)" workload install wasm-tools)
  fi
fi

if [[ -z "$have_rl" ]]; then
  echo "rl: clone https://github.com/robert-odonnell/roberts-launcher and run its scripts/launcher/install.sh --add-to-path." >&2
fi

echo
rl_run bash "$RL_ROOT/scripts/setup/linux.sh" --check
