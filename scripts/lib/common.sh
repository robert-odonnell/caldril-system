# Shared helpers for scripts/<group>/<verb>.sh (roberts-launcher's REGISTRY.md).
#
# A script declares its options in an OPTIONS table, one "flag|type|help|values"
# entry each, then calls rl_parse "$@":
#
#   rl_usage "Build the VM" "Configures and builds components/caldril-vm/ with a CMake preset."
#   OPTIONS=(
#     "--preset|enum|CMake configure preset|windows-msvc linux-gcc"
#     "--config|enum|Build configuration (default: debug)|debug release"
#     "--target|string[]|Build only these targets"
#     "--clean|switch|Reconfigure from scratch"
#     "--help|help|Show this help"
#   )
#   rl_parse "$@"
#
# Each flag becomes a variable named after it: --out-dir sets opt_out_dir.
# A switch is 1 or empty, a multiple option (type suffixed []) an array, and
# anything absent is empty, so the script applies its own defaults. Types are
# switch, string, int, number, enum (space-separated values last) and path;
# "help" marks --help, which prints the usage generated from the same table.
# The table is also what the launcher's validator (rl validate) and
# scripts/repo/validate-registry read to check the script against the registry.
# shellcheck shell=bash

RL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RL_SCRIPT="$(realpath --relative-to="$RL_ROOT" "${BASH_SOURCE[1]:-$0}" 2>/dev/null || basename "$0")"
RL_TITLE=""
RL_DESCRIPTION=""
RL_FLAGS=()
RL_TYPES=()
RL_HELPS=()
RL_VALUES=()
OPTIONS=()

rl_usage() {
  RL_TITLE="$1"
  RL_DESCRIPTION="${2:-}"
}

rl_option() {
  local flag="$1" type="$2" help="$3"
  shift 3
  RL_FLAGS+=("$flag")
  RL_TYPES+=("$type")
  RL_HELPS+=("$help")
  RL_VALUES+=("$*")
}

rl_die() {
  echo "error: $*" >&2
  exit 1
}

rl_print_help() {
  local index flag type base values
  echo "Usage: $RL_SCRIPT [options]"
  [[ -n "$RL_TITLE" ]] && { echo; echo "$RL_TITLE"; }
  [[ -n "$RL_DESCRIPTION" ]] && echo "$RL_DESCRIPTION"
  echo
  echo "Options:"
  for index in "${!RL_FLAGS[@]}"; do
    flag="${RL_FLAGS[$index]}"
    type="${RL_TYPES[$index]}"
    base="${type%\[\]}"
    values="${RL_VALUES[$index]}"
    case "$base" in
      switch) printf '  %s\n' "$flag" ;;
      enum) printf '  %s <%s>\n' "$flag" "${values// /|}" ;;
      *) printf '  %s <%s>\n' "$flag" "$base" ;;
    esac
    printf '      %s' "${RL_HELPS[$index]}"
    [[ "$type" == *"[]" ]] && printf ' (repeatable)'
    printf '\n'
  done
  printf '  --help\n      Show this help.\n'
}

rl_var_name() {
  local name="${1#--}"
  echo "opt_${name//-/_}"
}

rl_parse() {
  local index var type base value allowed ok entry flag help values
  for entry in "${OPTIONS[@]}"; do
    IFS='|' read -r flag type help values <<<"$entry"
    [[ "$type" == "help" ]] && continue
    rl_option "$flag" "$type" "$help" $values
  done
  for index in "${!RL_FLAGS[@]}"; do
    var="$(rl_var_name "${RL_FLAGS[$index]}")"
    if [[ "${RL_TYPES[$index]}" == *"[]" ]]; then
      eval "$var=()"
    else
      printf -v "$var" '%s' ""
    fi
  done

  while [[ $# -gt 0 ]]; do
    if [[ "$1" == "--help" || "$1" == "-h" ]]; then
      rl_print_help
      exit 0
    fi
    local found=""
    for index in "${!RL_FLAGS[@]}"; do
      if [[ "$1" == "${RL_FLAGS[$index]}" ]]; then
        found="$index"
        break
      fi
    done
    [[ -n "$found" ]] || rl_die "unknown option '$1' (see --help)"
    var="$(rl_var_name "${RL_FLAGS[$found]}")"
    type="${RL_TYPES[$found]}"
    base="${type%\[\]}"
    if [[ "$base" == "switch" ]]; then
      printf -v "$var" '%s' 1
      shift
      continue
    fi
    [[ $# -ge 2 ]] || rl_die "option '$1' needs a value"
    value="$2"
    case "$base" in
      int) [[ "$value" =~ ^-?[0-9]+$ ]] || rl_die "option '$1' needs an integer, not '$value'" ;;
      number) [[ "$value" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || rl_die "option '$1' needs a number, not '$value'" ;;
      enum)
        ok=""
        for allowed in ${RL_VALUES[$found]}; do
          [[ "${value,,}" == "$allowed" ]] && { ok=1; value="$allowed"; }
        done
        [[ -n "$ok" ]] || rl_die "option '$1' must be one of: ${RL_VALUES[$found]}"
        ;;
    esac
    if [[ "$type" == *"[]" ]]; then
      eval "$var+=(\"\$value\")"
    else
      printf -v "$var" '%s' "$value"
    fi
    shift 2
  done
}

# Prints a command, then runs it; a failure ends the script with its status.
rl_run() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

# The same, in a directory, without changing the caller's.
rl_run_in() {
  local directory="$1"
  shift
  printf '> (cd %q &&' "$directory"
  printf ' %q' "$@"
  printf ')\n'
  (cd "$directory" && "$@")
}

rl_require() {
  local command="$1" hint="$2"
  command -v "$command" >/dev/null 2>&1 || rl_die "required command '$command' was not found. $hint"
}

# One heavy piece of work at a time on this machine, across worktrees: a VM build, a package build, a run of a whole
# suite. rl_heavy "<what>" "$@", after rl_parse, runs the script again under the lock; a second script waits and says who
# holds it. The test runner takes the same lock (components/caldril-compiler/tests/TestGate.cs). The system releases it when
# the holding process ends, however it ends. RILL_HEAVY_LOCK=held says a caller already has it.
rl_heavy() {
  local what="$1" lock holder
  shift
  [[ "${RILL_HEAVY_LOCK:-}" != held ]] && command -v flock >/dev/null 2>&1 || return 0
  lock="${XDG_CACHE_HOME:-$HOME/.cache}/caldril/heavy.lock"
  holder="${lock%.lock}.holder"
  mkdir -p "$(dirname "$lock")"
  if ! flock --nonblock --close "$lock" true; then
    echo "Waiting for the machine-wide lock on heavy work, held by: $(cat "$holder" 2>/dev/null || echo unknown)" >&2
  fi
  # --close: a build server the work leaves running must not keep the lock.
  # shellcheck disable=SC2016
  RILL_HEAVY_LOCK=held exec flock --close "$lock" bash -c 'printf "%s\n" "$1" >"$2"; shift 2; exec bash "$@"' rl_heavy \
    "$what, process $$, since $(date +%H:%M), in $RL_ROOT" "$holder" "$RL_ROOT/$RL_SCRIPT" "$@"
}

# rl_cores "<n>": keeps this script and what it starts on that many processors, half of them when empty. Sets rl_core_count.
rl_cores() {
  local all
  all="$(nproc)"
  rl_core_count="${1:-$(((all + 1) / 2))}"
  [[ "$rl_core_count" -ge 1 && "$rl_core_count" -le "$all" ]] || rl_die "--cores is a number from 1 to $all, not '$rl_core_count'"
  [[ "$rl_core_count" -eq "$all" ]] || ! command -v taskset >/dev/null 2>&1 || taskset -cp "0-$((rl_core_count - 1))" $$ >/dev/null
}

# CMake's spelling of a registry configuration.
rl_cmake_config() {
  case "$1" in
    debug) echo Debug ;;
    release) echo Release ;;
    relwithdebinfo) echo RelWithDebInfo ;;
    *) rl_die "unknown configuration '$1'" ;;
  esac
}

rl_default_preset() {
  case "$(uname -s)" in
    Linux) echo linux-gcc ;;
    *) echo windows-msvc ;;
  esac
}

set -euo pipefail
