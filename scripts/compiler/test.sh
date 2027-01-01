#!/usr/bin/env bash
# Test the compiler solution (components/caldril-compiler/Caldril.Compiler.slnx).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Test the compiler" "Runs the everyday tier of the compiler's test projects (rl run verify.affected picks the tests a change reaches, which is what to use while working). A test that already passed on the same inputs is skipped, a run of more than 1,000 tests holds the machine-wide lock on heavy work, and the tests run the VM's Release tools (vm.build --config release --tools)."
OPTIONS=(
  "--config|enum|Build configuration (default: debug)|debug release"
  "--project|enum|Which test project (default: all)|all compiler backend rmod guard typescript grammarcheck"
  "--filter|string|A dotnet test --filter expression, e.g. FullyQualifiedName~CompileToolApplicationTests"
  "--tier|enum|The sweeps of the weekly tier are left out by default|everyday weekly all"
  "--force|switch|Run the tests that already passed on the same inputs too"
  "--no-build|switch|Test the existing build without restoring or building"
  "--help|help|Show this help"
)
rl_parse "$@"

configuration="$(rl_cmake_config "${opt_config:-debug}")"
case "${opt_project:-all}" in
  all) target=Caldril.Compiler.slnx ;;
  compiler) target=tests/Caldril.Compiler.Tests/Caldril.Compiler.Tests.csproj ;;
  backend) target=tests/Caldril.Backend.Tests/Caldril.Backend.Tests.csproj ;;
  rmod) target=tests/Caldril.Rmod.FragmentTests/Caldril.Rmod.FragmentTests.csproj ;;
  guard) target=tests/Caldril.ModuleGuard.Tests/Caldril.ModuleGuard.Tests.csproj ;;
  typescript) target=tests/Caldril.TypeScript.Frontend.Tests/Caldril.TypeScript.Frontend.Tests.csproj ;;
  grammarcheck) target=tests/Caldril.TypeScriptGrammarCheck.Tests/Caldril.TypeScriptGrammarCheck.Tests.csproj ;;
esac

export RILL_TEST_TIER="${opt_tier:-everyday}"
[[ -z "$opt_force" ]] || export RILL_TEST_FORCE=1
# -m:1: one test project at a time, since each already uses half the processors.
command=(dotnet test "$target" --configuration "$configuration" -m:1)
[[ -z "$opt_no_build" ]] || command+=(--no-build --no-restore)
[[ -z "$opt_filter" ]] || command+=(--filter "$opt_filter")
cd "$RL_ROOT/components/caldril-compiler"
rl_run "${command[@]}"
