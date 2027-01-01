#!/usr/bin/env bash
# The development build: the same bin/ tool set as package.build, rebuilt only where an input changed.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

rl_usage "Build bin/ for development, skipping what has not changed" "Builds the dev layout of bin/: caldril-compile and caldril-index from the Debug build with their assemblies beside them, caldril-disassemble, caldril-run, caldril-trace, caldril-debug and libcaldril_host.so as links to the Debug VM build, bin/std, and in bin/wasm the browser VM, bin/wasm/std and the examples, never deleting bin/wasm. Each step (vm, compiler, std, wasm-vm, wasm-bundle, and with --browser-compiler wasm-compiler) records a stamp of the SHA-256 of its inputs (scripts/dev/steps.json) and of its outputs, and does nothing when both still match. package.build and wasm.build are the CI path and are unchanged."
OPTIONS=(
  "--force|switch|Rebuild every step even when its stamp matches"
  "--browser-compiler|switch|Also publish the compiler for the browser (caldril-browser) into bin/wasm, which makes the bundle complete"
  "--skip-wasm|switch|Leave bin/wasm out"
  "--status|switch|Report each step's stamp without building; exits 1 when a step is stale"
  "--help|help|Show this help"
)
arguments=("$@")
rl_parse "$@"

[[ "$(uname -s)" == "Linux" ]] || rl_die "the dev layout is Linux only for now; use package.build and wasm.build on Windows"
rl_require node "Install Node 24 (scripts/setup/linux.sh)."
rl_require dotnet "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."

root="$RL_ROOT"
bin="$root/bin"
stamp() { node "$root/scripts/dev/stamp.mjs" "$@"; }
native="$root/components/caldril-vm/out/build/linux-gcc/Debug"
stage="$root/.scratch/dev"

now() { date +%s.%N; }
elapsed() { awk -v a="$1" -v b="$(now)" 'BEGIN { printf "%.1f", b - a }'; }

summary=()
steps=(vm compiler std)
if [[ -z "$opt_skip_wasm" ]]; then
  steps+=(wasm-vm)
  [[ -z "$opt_browser_compiler" ]] || steps+=(wasm-compiler)
  steps+=(wasm-bundle)
fi
[[ -z "$opt_skip_wasm" || -z "$opt_browser_compiler" ]] || rl_die "--browser-compiler needs bin/wasm; drop --skip-wasm"

# The tools of bin/ that are links to the Debug VM build, and the Release tools the compiler's tests run.
step_vm() {
  rl_run bash "$root/scripts/vm/build.sh" --config debug
  rl_run bash "$root/scripts/vm/build.sh" --config release --tools
  mkdir -p "$bin"
  local artifact
  for artifact in caldril-disassemble caldril-run caldril-trace caldril-debug libcaldril_host.so; do
    [[ -f "$native/$artifact" ]] || rl_die "the VM build completed without producing '$native/$artifact'"
    rl_run ln -sfn "$native/$artifact" "$bin/$artifact"
  done
}

# caldril-compile and caldril-index: one Debug build of the projects, then the two output directories side by side in bin/.
# They are copied, not linked or launched from where they are, because caldril-compile looks for std/ beside itself.
step_compiler() {
  # One parallel build of the listed projects and what they reference, through a solution filter over
  # components/caldril-compiler/Caldril.Compiler.slnx written beside the stamps.
  mkdir -p "$stage"
  node -e '
    const [steps, filter] = process.argv.slice(1);
    const fs = require("fs");
    const projects = JSON.parse(fs.readFileSync(steps, "utf8")).steps.compiler.projects;
    fs.writeFileSync(filter, JSON.stringify({solution: {path: "../../components/caldril-compiler/Caldril.Compiler.slnx",
      projects: projects.map(project => project.replace(/^components\/caldril-compiler\//, ""))}}, null, 2) + "\n");' \
    "$root/scripts/dev/steps.json" "$stage/dev.slnf"
  rl_run dotnet build "$stage/dev.slnf" --configuration Debug --nologo -v q
  mkdir -p "$bin"
  rl_run stamp sync --from components/caldril-compiler/src/csharp/tools/caldril-compile/bin/Debug/net10.0 --from components/caldril-compiler/src/csharp/tools/caldril-index/bin/Debug/net10.0 \
    --to bin --manifest bin/.dev/compiler.manifest
}

# bin/std: the TypeScript runtime library, built the way eng/build-linux.sh builds it, in a staging directory first.
step_std() {
  local work="$stage/std"
  rm -rf "$work"
  mkdir -p "$work/std"
  (cd "$work" && rl_run "$bin/caldril-compile" compile "$root/components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/Caldril.TypeScript.Runtime.rproj" \
    --output "$work/std/Caldril.TypeScript.Runtime.rhil")
  rl_run stamp sync --from .scratch/dev/std/std --to bin/std --manifest bin/.dev/std.manifest
  rm -rf "$work"
}

# The browser VM: the Emscripten build eng/build-wasm.sh makes, with its page scripts, staged and then synced
# into bin/wasm.
step_wasm_vm() {
  rl_heavy "the browser VM build (dev.build)" "${arguments[@]}"
  local configuration=Release vm="$root/components/caldril-vm" work="$stage/wasm-vm" artifact script
  # shellcheck source=scripts/dev/emscripten.sh
  source "$root/scripts/dev/emscripten.sh"
  require() { rl_require "$1" "$2"; }
  emscripten_discover
  (
    emscripten_export
    build="$vm/out/build/emscripten"
    rl_run cmake -S "$vm" -B "$build" -G Ninja "-DCMAKE_TOOLCHAIN_FILE=$toolchain_file" \
      "-DCMAKE_BUILD_TYPE=$configuration" -DBUILD_TESTING=OFF
    rl_run cmake --build "$build" --target rill_vm_browser rill_vm_native_service_test
  )
  rm -rf "$work"
  mkdir -p "$work"
  for artifact in caldril-vm.js caldril-vm.wasm; do
    [[ -f "$vm/out/build/emscripten/$artifact" ]] || rl_die "the VM build completed without producing '$vm/out/build/emscripten/$artifact'"
    cp "$vm/out/build/emscripten/$artifact" "$work/"
  done
  for script in caldril-runtime.js caldril-worker.js caldril-service-bridge.js caldril-files.js; do
    cp "$vm/src/tools/browser/$script" "$work/"
  done
  rl_run stamp sync --from .scratch/dev/wasm-vm --to bin/wasm --manifest bin/.dev/wasm-vm.manifest
  rm -rf "$work"
}

# The compiler for the browser, published as wasm.build publishes it, into a staging directory first.
step_wasm_compiler() {
  local work="$stage/wasm-compiler"
  rm -rf "$work"
  rl_run env ContinuousIntegrationBuild=true dotnet publish "$root/components/caldril-compiler/src/csharp/tools/caldril-browser/caldril-browser.csproj" --configuration Release "-p:WasmAppDir=$work"
  rl_run stamp sync --from .scratch/dev/wasm-compiler --to bin/wasm --manifest bin/.dev/wasm-compiler.manifest
  rm -rf "$work"
}

# bin/wasm/std (from bin/std) and the example the TypeScript page compiles.
step_wasm_bundle() {
  local work="$stage/wasm-bundle"
  rm -rf "$work"
  mkdir -p "$work/std" "$work/examples"
  cp "$bin"/std/* "$work/std/"
  cp "$root/examples/familytree.ts" "$work/examples/"
  rl_run stamp sync --from .scratch/dev/wasm-bundle --to bin/wasm --manifest bin/.dev/wasm-bundle.manifest
  rm -rf "$work"
}

run_step() {
  local name="$1" function="$2" started line
  if line="$(stamp check "$name" ${opt_force:+--force})"; then
    echo "skip   $line"
    summary+=("$name skipped")
    return 0
  fi
  if [[ -n "$opt_status" ]]; then
    echo "stale  $line"
    stale=1
    return 0
  fi
  echo "build  $line"
  started="$(now)"
  "$function"
  stamp write "$name"
  summary+=("$name built in $(elapsed "$started") s")
}

stale=""
total="$(now)"
if [[ -z "$opt_status" ]]; then
  if [[ -x "$bin/caldril-compile" && ! -f "$bin/.dev/layout" ]]; then
    echo "note: bin/ holds the packaged layout; the dev layout replaces its tools (package.build restores it)"
  fi
fi

for name in "${steps[@]}"; do
  run_step "$name" "step_${name//-/_}"
done

if [[ -n "$opt_status" ]]; then
  [[ -z "$stale" ]] || exit 1
  exit 0
fi
mkdir -p "$bin/.dev"
echo dev > "$bin/.dev/layout"
echo "dev.build: $(IFS=';'; echo "${summary[*]}" | sed 's/;/; /g'); total $(elapsed "$total") s"
