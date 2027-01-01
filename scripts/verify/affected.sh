#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"
rl_usage "Test what a change affects" "The command to use while working. Builds and tests what the diff from origin/main reaches, the components' files included, in the everyday tier: the checks it touches, and the test classes that go with the changed sources. A test that already passed on the same inputs, in any worktree, is skipped. --everyday, once before landing, runs the whole everyday tier of the projects the change reaches. --all is the full set, which verify.weekly runs."
OPTIONS=(
  "--base|string|Compare against the merge base with this ref (default: origin/main)"
  "--everyday|switch|Run every everyday test of the projects the change reaches, not only the classes that go with it"
  "--all|switch|Run the full set, both tiers"
  "--list|switch|Print the selection and exit"
  "--merge|string|List the changes introduced by this merge over its first parent"
  "--help|help|Show this help"
)
rl_parse "$@"
[[ -z "$opt_all" || -n "$opt_list" ]] || rl_heavy "every check (verify.affected --all)" "$@"
exec node "$RL_ROOT/scripts/verify/affected.mjs" "$@"
