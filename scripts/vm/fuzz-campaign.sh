#!/usr/bin/env bash
# The standing fuzz campaign under the sanitizers (engineering/threat-model.html, W3;
# engineering/vm-loader-hardening.html, "The nightly campaign").
set -euo pipefail
ulimit -c 0
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Run the fuzz campaign under the sanitizers" "Builds rill_vm_loader_fuzz with AddressSanitizer and UndefinedBehaviorSanitizer (linux-gcc-asan, Release) and runs the loader mutator and the interpreter-directed mutator over components/caldril-vm/tests/fuzz/seeds and its programs for a time budget, each under a supervisor that restarts it after a crash or a hang. Each finding is minimised and saved with its replay command under <reports>/<date>. One summary line is printed last and appended to <reports>/summary.log. Exits 1 on a finding, 2 when the campaign itself failed."
OPTIONS=(
  "--minutes|int|How long the campaign fuzzes (default: 75)"
  "--jobs|int|2: the two mutators side by side, each for the whole time; 1: one after the other, each for half of it (default: 2)"
  "--seed|int|The generators' seed (default: today's date as YYYYMMDD, UTC)"
  "--budget|int|Instructions an interpreter mutant may run (default: 30000)"
  "--reports|path|Where the dated report directories go (default: artifacts/fuzz-campaign)"
  "--no-build|switch|Run the existing sanitizer build without building"
  "--help|help|Show this help"
)
rl_parse "$@"

minutes="${opt_minutes:-75}"
jobs="${opt_jobs:-2}"
seed="${opt_seed:-$(date -u +%Y%m%d)}"
budget="${opt_budget:-30000}"
[[ "$jobs" == 1 || "$jobs" == 2 ]] || rl_die "--jobs must be 1 or 2"
(( minutes > 0 )) || rl_die "--minutes must be positive"
reports="${opt_reports:-$RL_ROOT/artifacts/fuzz-campaign}"

# One directory a run: the date, and a number after it for a second run that day.
day="$(date -u +%F)"
directory="$reports/$day"
for (( run = 2; ; ++run )); do
  [[ -e "$directory" ]] || break
  directory="$reports/$day-$run"
done
mkdir -p "$directory"
directory="$(cd "$directory" && pwd)"

if [[ -z "$opt_no_build" ]]; then
  rl_run bash "$RL_ROOT/scripts/vm/build.sh" --preset linux-gcc-asan --config release --target rill_vm_loader_fuzz
fi
fuzzer="$RL_ROOT/components/caldril-vm/out/build/linux-gcc-asan/Release/rill_vm_loader_fuzz"
[[ -x "$fuzzer" ]] || rl_die "'$fuzzer' was not found; run without --no-build"

# The sanitizers' options, as the preset's CTest runs set them (components/caldril-vm/CMakePresets.json):
# nothing recovers, so the first report ends the child it happened in.
export ASAN_OPTIONS="${ASAN_OPTIONS:-detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1:check_initialization_order=1}"
export UBSAN_OPTIONS="${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1}"

seconds=$(( minutes * 60 ))
[[ "$jobs" == 2 ]] || seconds=$(( seconds / 2 ))
common=(--seeds "$RL_ROOT/components/caldril-vm/tests/fuzz/seeds" --seeds "$RL_ROOT/components/caldril-vm/tests/fuzz/seeds/programs" --seed "$seed"
        --time-limit "$seconds" --campaign-dir "$directory")
loader=("$fuzzer" --mutator loader "${common[@]}")
interp=("$fuzzer" --mutator interp --budget "$budget" "${common[@]}")

loader_status=0
interp_status=0
if [[ "$jobs" == 2 ]]; then
  printf '>'; printf ' %q' "${loader[@]}"; printf ' > %q 2>&1 &\n' "$directory/loader.log"
  "${loader[@]}" > "$directory/loader.log" 2>&1 &
  loader_pid=$!
  printf '>'; printf ' %q' "${interp[@]}"; printf ' > %q 2>&1\n' "$directory/interp.log"
  "${interp[@]}" > "$directory/interp.log" 2>&1 || interp_status=$?
  wait "$loader_pid" || loader_status=$?
else
  printf '>'; printf ' %q' "${loader[@]}"; printf ' > %q 2>&1\n' "$directory/loader.log"
  "${loader[@]}" > "$directory/loader.log" 2>&1 || loader_status=$?
  printf '>'; printf ' %q' "${interp[@]}"; printf ' > %q 2>&1\n' "$directory/interp.log"
  "${interp[@]}" > "$directory/interp.log" 2>&1 || interp_status=$?
fi

# Each supervisor ends with one line, "fuzz-campaign: mutator=... findings=N", and
# a FINDING line for each finding.
result() { sed -n 's/^fuzz-campaign: mutator=//p' "$1" | tail -n 1; }
loader_line="$(result "$directory/loader.log")"
interp_line="$(result "$directory/interp.log")"
findings=0
for line in "$loader_line" "$interp_line"; do
  count="$(sed -n 's/.* findings=\([0-9]*\).*/\1/p' <<<"$line")"
  findings=$(( findings + ${count:-0} ))
done
status=0
(( findings == 0 )) || status=1
state="findings=$findings"
if [[ -z "$loader_line" || -z "$interp_line" || "$loader_status" == 2 || "$interp_status" == 2 ]]; then
  status=2
  state="$state ERROR (loader exit $loader_status, interp exit $interp_status)"
fi
summary="fuzz-campaign $day seed=$seed minutes=$minutes jobs=$jobs: ${loader_line:-loader: no summary} | ${interp_line:-interp: no summary} | $state | $directory"
grep -h '^  FINDING' "$directory/loader.log" "$directory/interp.log" > "$directory/findings.txt" || true
echo "$summary" > "$directory/summary.txt"
echo "$summary" >> "$reports/summary.log"
[[ ! -s "$directory/findings.txt" ]] || cat "$directory/findings.txt"
echo "$summary"
exit "$status"
