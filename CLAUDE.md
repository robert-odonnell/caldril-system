# caldril-system — working notes for agents and humans

The Caldril system runs TypeScript: the compiler `caldril-compile` (C#, `Caldril.TypeScript.Frontend`), `rdpg`, `caldril-shapes`, the VM
(C++20: Visual C++ on Windows, GCC 15 on Linux, Emscripten 3.1.56 for the browser), the native Host ABI and the .NET and browser hosts, the `rl`
script launcher and the script-registry contract. Project references include [README.md](README.md), the
[specification](spec/README.html).

## The specification and the code

The [specification](spec/README.html) is made of rules with ids, such as `VM-LOAD-019`, and numbered clauses.

- Put `// spec: VM-LOAD-019(2)` above the most specific function or test (`# spec:` in scripts and YAML, `-- spec:` in SQL).
  On code it means that the code implements the clause, on a test that the test verifies it. Define an id once.
- What you find in the code goes into the code, in a line above the function or test it is about. In C# and C++ it is a
  pragma, in TypeScript a comment with the same words (`// bug …`).
  - `#pragma bug OWNER/REPOSITORY#41: the second guard starts at the wrong token`: something is wrong and you don't repair it now.
    An issue, or a reason, or both.
  - `#pragma workaround dotnet/roslyn#1234: the generator runs twice`: this would be simpler if somebody else fixed something.
  - `#pragma limits VM-LOAD-015(2): at most 255 slots`: the code carries the clause out, but not all of it. It stands instead of
    `implements`, and the clause still needs a test.
  - `#pragma assumes VM-GC-002(1)`: this works only while that rule holds, and doesn't carry it out.
  - `#pragma proposes: a slot is never negative`: the specification should say this and doesn't. Never change a rule to fit your
    code: propose it.
  - Take a line out with what it speaks of: the bug is repaired, the issue closed, the rest built.
- When code and a rule disagree, fix the wrong side and say what you fixed. If you cannot tell which is wrong, ask.
- Documents under `engineering/` are a record of how choices were reached, not a source of truth.

## Safe by default: Caldril's north star

When a design choice trades safety for convenience, the safe behaviour is the default and the
unsafe one needs the owner's explicit choice, stated in the spec. Stale, mismatched, forged or unexplained input
is refused or traps; it is never silently accepted or mixed. The worked examples so far:

- the isolate is the authority boundary, and capabilities cannot be forged across it (VM-CAP-002);
- every imported module is pinned by SHA-256, and a stale or torn set is refused at load (VM-LOAD-012);
- a stale heap handle traps for ever; slots are recycled only once a full collection proves no
  handle remains (VM-VAL-003);
- imports of one native symbol with different signatures are refused at load (VM-NATIVE-001);
- a stale reference is refused before the slot it would be written to changes (VM-GC-011(2)).

Check new designs, reviews and agent briefs against this principle explicitly.

## Running tests

- Run the tests of what you are changing. `rl run verify.affected -- --list` shows what a change reaches;
  `rl run verify.affected` runs it.
- Whole suites, the corpora and the packaging checks take long; a change does not need them.
- All projects must compile without errors, and a commit says which tests are known to fail. Only a tag says that a
  version was checked.
- The specification, the TypeScript profile and each program's expected result are the acceptance criteria.

## Design and integration

Changes to the TypeScript profile, VM or ABI need a rationale in the Caldril
specification. Keep application-specific policy in the host.

- **Scripts**: every developer command is a PowerShell 7 / bash pair listed in
  [`scripts/registry.json`](scripts/registry.json), following caldril-launcher's
  [registry conventions](https://github.com/Cloud-Disruptor/caldril-launcher/blob/main/REGISTRY.md). `rl`, the launcher, is a prerequisite like CMake,
  installed from [Cloud-Disruptor/caldril-launcher](https://github.com/Cloud-Disruptor/caldril-launcher) into `~/.local/bin`; changes to
  it go there. After changing scripts: `rl run repo.validate-registry` must report 0 errors.
- **Where to build on Linux**: use the Linux file system in WSL (Ubuntu 24.04),
  for example `~/src/caldril-system`. `scripts/setup/linux.sh` installs GCC 15,
  CMake, Ninja, PowerShell 7, Node 24 and .NET 10 with wasm-tools. Run
  `rl run repo.verify` for the Linux phase gate. See “Running tests” above for targeted checks.
- **Two ways to build `bin/`**: the dev path and the CI path.
  - **Dev path, between edits and `verify.fast`:** `rl run dev.build` builds the dev layout of `bin/`
    from the Debug outputs (`caldril-compile` and `caldril-index` with their assemblies beside them, `caldril-disassemble`, `caldril-run`,
    `caldril-trace`, `caldril-debug` and `libcaldril_host.so` as links to the Debug VM build, `bin/std/Caldril.TypeScript.Runtime.rhil`
    for the compiler, and the browser VM, `std` and examples in `bin/wasm`). It reuses unchanged outputs.
    A TypeScript project without `main:` publishes a `.rhil` object. Pass the full set of objects to
    `caldril-compile compile` for a program or `caldril-compile link --host` for a host. Run the resulting `.rmod` by itself.
    Keep the library's origin name and object digest when checking provider keys.
    `--browser-compiler` adds the `caldril-browser` publish, which a complete `bin/wasm` needs (`wasm.test`).
    `rl run dev.build -- --status` says what would rebuild; `--force` rebuilds. One project:
    `rl run compiler.build -- --project <name>`. `verify.fast` says which layout it found and fails on
    a dev layout whose stamps are out of date.
  - **CI path, for gates and release packages:** `package.build`, `wasm.build`,
    `repo.build`, `repo.verify` and the fresh-clone gate rebuild everything in Release, replace `bin/`
    and delete `bin/wasm`. Their output is the packaged layout. Use them for `repo.verify`, a
    phase gate, a release package, and whenever a result must not depend on the Debug build or on
    stamps.
  `eng/verify-windows.ps1` (MSVC) checks a Windows build.

## Determinism rules that apply here

1. **VM math gives identical bits in every environment.** Every `f64` transcendental goes through the
   bundled fdlibm port in `components/caldril-vm/third_party/ieee754`; never call `<cmath>` transcendentals from
   the VM. Native and WebAssembly builds must both pass `components/caldril-vm/tests/portable/fixtures/f64-math.bin`,
   which a native build records with `rl run vm.generate-math-fixture`.
2. **Explicit floating-point flags**: `/fp:precise` on MSVC (configure fails on inherited
   `/fp:fast` or `/fp:contract`), `-ffp-contract=off -fno-fast-math` on GCC, clang and
   Emscripten.
3. The native and wasm VMs must print identical results for the same program; a
   difference is a bug, not a tolerance.

## Commits

Sentence-case subject saying what changed; a body with the why, what was run if anything,
and which tests are known to fail. A design choice's lasting reason is written in plain words where the design is
specified: the spec chapter's rule, or the component's README.

## Engineering rules

1. Pinning is taking a version or commit of something: a record, not an activity, with no further burden.
2. No hashing for its own sake, and no hashing of hashes.
3. Byte-identical results are not required in general. The exception is math, which is contained by the
   determinism rules above.
4. Contracts exist for a reason: rely on them. If a contract cannot be trusted, fix the contract.
5. A missing feature in a dependency is raised as an issue and fixed at the source, never worked around.
6. Engineering decisions are logs, not a source of truth.
