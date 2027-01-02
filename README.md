# Caldril

Try the [TypeScript playground](https://caldril.dev/) to compile a program in your browser,
run it with a chosen instruction limit and download the resulting `.rmod` file.
The [developer guide](https://caldril.dev/guide) shows how to run it locally.

To run guest TypeScript inside a .NET, C or C++ app, see the
[Caldril embedding package](https://github.com/robert-odonnell/caldril-embedding). One NuGet file includes the compiler,
standard library and VM for Windows x64 and Linux x64.
[Install the SDK](https://caldril.dev/embedding) or
[try an approval in two .NET processes](https://caldril.dev/durable#approval).

This repository contains the Caldril system described by [`spec`](spec/README.html):

- [`vm`](components/caldril-vm/README.md) is the standalone RMOD v10 runtime and toolchain written
  in C++20, built with Visual C++ on Windows, GCC 15 on Linux, and Emscripten
  for the browser.
- [`compiler`](components/caldril-compiler/README.md) is the TypeScript compiler, its runtime library and the
  RMOD assembler, written in C# 14 for .NET 10.
- [`rdpg`](components/caldril-rdpg/README.md) supplies the lexer/parser generator used by the compiler.
- [`shapes`](components/caldril-shapes/README.md) is the algebra of object shapes: what a type says about
  an object's members, and which of them a copy, a listing or a check may show.
- [`contracts`](components/caldril-contracts/README.md) declares the intrinsic table and the world-service
  contracts, from which the compiler's and the VM's copies are generated.
- [`embedding`](components/caldril-embedding) contains the .NET, C and C++ SDK, its examples
  and the tests for the [Caldril NuGet package](https://www.nuget.org/packages/Caldril/).
- [`caldril-com`](components/caldril-com/README.md) hosts the project overview at [caldril.com](https://caldril.com/).
- [`caldril-dev`](components/caldril-dev/README.md) contains the [playground, guides and execution explorer](https://caldril.dev/).

A TypeScript library builds to a [HIL object file](spec/40-compiler/29-hil-object-files.html) (`.rhil`).
The compiler links the program, its libraries and the runtime code it uses before
choosing storage and generating one `.rmod`. The VM runs that image on its own.
Rebuild older libraries from source before linking them with this toolchain.

The [project roadmap](engineering/roadmap.html) records milestones, open work and owner decisions up to 2026-12-04.

## Commands

| Command | What it does |
| --- | --- |
| `caldril-compile` | Compiles a TypeScript file or project. A library produces a `.rhil` object and an application produces a `.rmod` program. |
| `caldril-index` | Builds a source index or reads the declarations in a library object. |
| `caldril-run` | Runs a compiled program with the permissions you grant. |
| `caldril-debug` | Starts the interactive debugger or a debug adapter. |
| `caldril-disassemble` | Prints a module's tables and bytecode. |
| `caldril-trace` | Runs a program and writes its instruction trace to standard error. |

The [command list](scripts/toolchain/commands.json) is shared by the Linux and Windows
package builds and the installer. The [browser compiler](components/caldril-compiler/src/csharp/tools/caldril-browser)
is a separate WebAssembly build.

## Toolchains

| | Windows | Linux (Ubuntu 24.04) |
|---|---|---|
| C++ (VM, `caldril_host`, tools) | Visual C++ (Visual Studio 18), preset `windows-msvc` | GCC 15 (`g++-15`), preset `linux-gcc` |
| Build driver | CMake 3.25+ and Ninja (Visual Studio's or your own) | CMake 3.25+ and Ninja (apt) |
| .NET | the SDK `components/caldril-compiler/global.json` accepts (10.0.301 or a later 10.0 feature band); packing the compiler libraries, as `package.build` and `toolchain.install` do on clean trees, needs 10.0.400 or later | the same, from `dotnet-install.sh` |
| Browser VM | Emscripten 3.1.56 from the `wasm-tools` workload | the same release, from the workload's Linux packs |
| Scripts and checks | PowerShell 7, Node 24 | PowerShell 7, Node 24, bash |
| Script launcher | `rl`, from [roberts-launcher](https://github.com/robert-odonnell/roberts-launcher) | the same |

Both C++ toolchains build C++20 with warnings as errors and with the
floating-point flags named explicitly (`/fp:precise`; `-ffp-contract=off
-fno-fast-math`), so the native VMs and the browser VM compute the same bits.

From a clean checkout with its submodules at the recorded commits, run
`rl run toolchain.install`. This runs `package.build` in Release and installs
the package under `~/.local` on Linux or `%LOCALAPPDATA%\Programs\Caldril` on
Windows. To choose another location, run `rl run toolchain.install -- --prefix <dir>`.
The installer prints the line to add if the prefix's `bin` is missing from
PATH. It leaves profiles alone and refuses to overwrite existing commands.

In any folder containing a copy of `examples/familytree.ts`, run

```
caldril-compile familytree.ts --level 4
caldril-run familytree.rmod --allow console:write
```

The commands in `bin` use `share/caldril/current`, a link on Linux and a version
file read by .cmd launchers on Windows. There, `share\caldril\latest` is a junction
to the same version, for programs that need the directory of executables. Only a complete copy under
`share/caldril/<full caldril-system commit>` becomes current. Reinstalling the
same commit reuses it without building and restores missing command links.
Run `rl run toolchain.uninstall` to remove the commands and all installed
versions, with `-- --prefix <dir>` if they are under another prefix. It asks
first; without a prompt, run `rl run toolchain.uninstall --yes`.

## Dispatch: async fibers, isolates and dependency injection

[Dispatch](examples/dispatch.ts) compares courier quotes for a parcel.
From the repository root, publish the [courier library](examples/dispatch/carriers.ts)
and pass its object to the application compile. The first command builds
`Carriers.rhil`. The second links it into `dispatch.rmod`.

```
bin/caldril-compile examples/dispatch/Carriers.rproj --level 4 --output examples/Carriers.rhil
bin/caldril-compile examples/dispatch.ts --level 4 --reference examples/Carriers.rhil
bin/caldril-run examples/dispatch.rmod --allow "console:read,write" --allow spawn:invoke --allow "clock:invoke,delegate"
```

In VS Code, open the `examples` folder and run **Caldril: Compile Project** on
`dispatch/Carriers.rproj` first. The workspace writes outputs to `examples/bin`.
The `references:` list in `dispatch.rproj` selects `bin/Carriers.rhil`.
Compile that project and run its debug configuration. When the library changes,
rebuild it and compile the application again.

Type `demo` to run three scenarios. For a 3 kg parcel going 12 km, Bike
wins at $8.20. Switch to peak pricing and Van wins at $13.90. For an 8 kg
parcel, Bike declines and the other two couriers still return quotes.
Try your own comparison at the prompt.

```
providers
quote 3 12
peak
quote 3 12
standard
quote 20 60
quit
```

- **Dependency injection.** The library registers each courier with
  `provide`. The desk discovers them with `providers(Carriers)`. Its
  constructor takes a pricing policy, so switching policies leaves the
  couriers alone. Add a new `Carrier` implementation and a `provide` call
  in the library, then recompile both modules to try a fourth courier.
- **Fibers.** One async task per courier starts before `Promise.all`
  joins them. The timestamps show three simulated waits of 150, 300 and
  450 ms overlapping. No network connection is needed.
- **Isolates.** Each worker uses its provider key to construct a fresh
  courier. It gets clock access for its timer and uses `request` to ask
  the parent for a surcharge. The parent keeps the console, handles the
  pricing request and catches failures independently for each worker.

## Interactive SemVer demo

From the repository root, use the packaged tools to run [SemVer lab](examples/semver.ts).

```
bin/caldril-compile examples/semver.ts --level 4
bin/caldril-run examples/semver.rmod --allow "console:read,write" --allow "fs:read,write"
```

Try these commands at the `semver>` prompt.

```
preview core minor
bump core major
dep api core ^2.0.0
list
reload
help
```

The preview leaves `core` at 1.4.2. The major bump to 2.0.0 blocks five apps.
Changing the range on `api` clears both `api` and its dependent `shop`.
Use `add`, `dep`, `undep` and `remove` to experiment with your own apps.

On first run the demo creates `semver.json` in the working directory with
seven sample apps. It reads the file at startup and saves each successful
edit immediately. `preview` leaves the file unchanged. Use `reset yes` to
replace the saved data with the original sample.

You can also edit the UTF-8 JSON file and type `reload`. For example, a
two-app file looks like this.

```json
[
  { "name": "core", "version": "1.4.2", "dependencies": [] },
  { "name": "api", "version": "2.1.0", "dependencies": [
    { "target": "core", "range": "^1.3.0" }
  ] }
]
```

The demo checks the file for outside edits before saving. If a reload fails,
correct the file and try `reload` again. Each dependency must name an existing
app. Only the fields shown above are saved.

The demo models one installed version per app. It checks stable `X.Y.Z`
versions against exact, `^`, `~`, `>=` and `*` ranges. A blocked app has
an unsatisfied range or depends on a blocked app. Range checks alone cannot
establish API compatibility.

## Scripts

Every developer task has a PowerShell 7 script and a bash script with the same
options under [`scripts`](scripts), listed in
[`scripts/registry.json`](scripts/registry.json) as the launcher's
[registry conventions](https://github.com/robert-odonnell/roberts-launcher/blob/main/REGISTRY.md) describe. Each script
prints the commands it runs, so it doubles as documentation of them; `--help`
(bash) or `Get-Help` (PowerShell) shows its options. The main ones:

| Id | Script | Does |
|---|---|---|
| `setup.linux`, `setup.windows` | `scripts/setup/linux.sh`, `scripts/setup/windows.ps1` | install (Linux) or check (Windows) the toolchain |
| `vm.build`, `vm.test` | `scripts/vm/{build,test}` | build the VM with a preset, run CTest |
| `embedding.build` | `scripts/embedding/build` | build the native libraries, pack Caldril or test the package with clean hosts |
| `vm.fuzz`, `vm.fuzz-seeds` | `scripts/vm/{fuzz,fuzz-seeds}` | mutate real modules against the loader, under the sanitizer preset if asked; recompile its seeds ([hardening](engineering/vm-loader-hardening.html)) |
| `compiler.test`, `rdpg.test`, `shapes.test`, `hosting.test` | `scripts/<component>/test` | the .NET suites; all but `shapes.test` take `--filter` |
| `dev.build` | `scripts/dev/build` | the development layout of `bin`, from Debug outputs |
| `package.build` | `scripts/package/build` | the packaged toolchain in `bin` |
| `toolchain.install` | `scripts/toolchain/install` | install the Release package or switch to an installed commit |
| `toolchain.uninstall` | `scripts/toolchain/uninstall` | remove the installed commands and versions; `--yes` runs it without a prompt |
| `vscode.build`, `vscode.package` | `scripts/vscode/{build,package}` | compile the VS Code extension; write its `.vsix` to `artifacts/packages` |
| `examples.test` | `scripts/examples/test` | compile and run every example from `bin` |
| `sdk.test` | `scripts/sdk/test` | a standalone Emscripten host against `bin/sdk` |
| `wasm.build`, `wasm.test`, `run.serve` | `scripts/wasm/*`, `scripts/run/serve` | the browser bundle, its Node tests, its dev server |
| `wasm.publish` | `scripts/wasm/publish` | the compiler's wasm package, `@caldril/compiler-wasm` ([compiler](components/caldril-compiler/README.md#the-published-package)) |
| `run.compile`, `run.module`, `run.disassemble` | `scripts/run/*` | `caldril-compile compile`, `caldril-run`/`caldril-trace`, `caldril-disassemble` |
| `docs.check`, `conformance.check` | `scripts/docs/check`, `scripts/conformance/check` | the documentation gates |
| `repo.build`, `repo.verify`, `repo.clean` | `scripts/repo/*` | everything, the clean-clone gate, delete build output |
| `verify.affected` | `scripts/verify/affected` | the checks a change needs; `-- --list` only shows them |
| `programs.test` | `scripts/programs/test` | compare generated programs with Node: 6,000 of them, every one with `-- --all` |
| `full.test` | `scripts/full/test` | every generated program, the HIL and VM tests and the front-end suite, in one table of Pass and Fail |
| `repo.validate-registry` | `scripts/repo/validate-registry` | check the registry against the scripts |

[`rl`](https://github.com/robert-odonnell/roberts-launcher), the launcher, runs any of them by id with
bash-style options on either platform (`rl run vm.test --config release`), lists
and explains them (`rl list`, `rl show vm.test`), and checks the registry
(`rl validate`). It is a prerequisite like CMake: build and install it from its own
repository (`scripts/launcher/install.sh --add-to-path`, or `install.ps1 -AddToPath`).

For example, `scripts/vm/test.sh --config release --filter portable-math` or
`pwsh scripts/vm/test.ps1 -Config release -Filter portable-math`.

## Windows build and test

Install PowerShell 7, the .NET 10 SDK, and Visual Studio or Visual Studio Build
Tools with the **Desktop development with C++** workload. CMake 3.25 or later
and Ninja may be installed separately or supplied by Visual Studio.

From the repository root, run the complete clean-clone gate:

```powershell
pwsh -NoProfile -File .\eng\verify-windows.ps1
```

The script uses `vswhere` to find the current Visual Studio installation,
imports its x64 `VsDevCmd` environment, and verifies that `cl.exe` is the active
C++ compiler. After the documentation, conformance and intrinsic-table checks it creates a
clean packaged `bin` layout. It then configures, builds, and tests the VM under the stable
`components/caldril-vm/out/build/windows-msvc` tree, builds the Release tools that the compiler's
tests run, and restores, builds, and tests `components/caldril-compiler/Caldril.Compiler.slnx` with the
SDK pinned by `components/caldril-compiler/global.json`, and the other .NET suites. Finally it compiles
and executes every checked-in example through the packaged tools. The component gates remain independently
runnable as `eng/check-docs.ps1`, `eng/test-windows.ps1`,
`eng/build-windows.ps1`, and `eng/test-examples.ps1`.

Visual C++ is the intended Windows toolchain. Ninja Multi-Config is only the
build driver; compiled C++ still goes through Microsoft's `cl.exe`, without
pinning the repository to a particular Visual Studio release.

## Windows build artifacts

To build the compiler and VM tools without running tests, and collect them in
the repository-root `bin` directory, run:

```powershell
pwsh -NoProfile -File .\eng\build-windows.ps1
```

The default configuration is `Release`. Pass `-Configuration Debug` for debug
artifacts. `caldril-compile.exe` and `caldril-index.exe` are self-contained single-file `win-x64`
applications, so they do not require an installed .NET runtime. The output also
contains the native `caldril-disassemble.exe`, `caldril-run.exe`, `caldril-trace.exe`, and `caldril-debug.exe`
tools plus any available symbol files. The compiler reads the runtime object
from `bin/std/Caldril.TypeScript.Runtime.rhil`. Keep that object with the matching
compiler when relocating the toolchain.

After building, the packaged example gate can be rerun without rebuilding:

```powershell
pwsh -NoProfile -File .\eng\test-examples.ps1
```

## Linux build and test

On Ubuntu 24.04, install the toolchain once (it installs only what is missing,
and `--check` just reports):

```bash
scripts/setup/linux.sh
```

Then run the clean-clone gate, the Linux counterpart of the Windows one:

```bash
eng/verify-linux.sh
```

It runs the documentation, conformance and intrinsic-table checks, then
`eng/build-linux.sh`, which packages `bin` as the Windows build does (with `caldril-compile` as a
native `linux-x64` program, `caldril-index` as a self-contained one, and `libcaldril_host.so` beside
the tools, which find it through `$ORIGIN`), then `eng/test-linux.sh`, which builds and tests the
VM with GCC 15 under `components/caldril-vm/out/build/linux-gcc` and restores, builds and tests
rdpg, shapes, the compiler and the hosting library against it, then the packaged example
gate, and finally `eng/test-host-sdk.sh`, which builds a native and a .NET host and a program using
the compiler packages against the SDK alone, and `scripts/sdk/test.sh`, which does the same for an
Emscripten host. `Rdpg.Framework.Tests` targets .NET Framework and runs on Windows only.

## Embed TypeScript in your app

The [.NET, C and C++ examples](https://github.com/robert-odonnell/caldril-embedding/tree/main/examples)
are in `components/caldril-embedding`. After pulling the system repository,
run `git submodule update --init --recursive` to check out the matching compiler, VM and SDK.

For a program that waits on a service, use the stepped machine in `Caldril`
to save and restore the guest. The optional `Caldril.Durable` packages coordinate
replies, leases, limits and retries across workers. See the
[durable execution guide](https://github.com/robert-odonnell/caldril-embedding/blob/main/DURABLE.md)
and [approval example](https://github.com/robert-odonnell/caldril-embedding/tree/main/examples/durable).

To build the NuGet packages, use the same system revision and the same
line endings on Windows and Linux. The compiler embeds the standard library's
source text. For fresh build checkouts, the following command keeps the original
line endings on both platforms.

```sh
git -c core.autocrlf=false clone --recurse-submodules https://github.com/robert-odonnell/caldril-system.git
```

1. Run `rl run embedding.build -- --mode native` on each x64 platform. The compiler uses
   Native AOT. Linux needs GCC 15 and the zlib development headers. Windows needs the
   x64 Visual C++ tools.
2. Bring both output directories together under `components/caldril-embedding/out/assets/`, keeping
   `win-x64/` and `linux-x64/` separate. Run `rl run embedding.build -- --mode pack`.
3. Copy all five `.nupkg` files to `components/caldril-embedding/out/feed/` on both platforms. Run
   `rl run embedding.build -- --mode test` on each one. This restores an empty consumer
   cache, runs the packaged examples, checks service grants, budgets and process restarts, then publishes
   and runs a Native AOT host.

Use the same `--version` for pack and test to override `0.1.0-preview.3`. The
`packages` workflow also builds and tests these packages. Download the `Caldril-NuGet`
artifact after both consumer jobs pass. NuGet publication is manual.

## Host SDK

A host embeds Caldril through `bin/sdk`, which the package build writes. It needs
none of the components' sources:

| Path | Contents |
|---|---|
| `include/caldril/` | the Host ABI headers: `caldril_host.h`, `caldril_native.h`, `caldril_stdhost.h`, `services.h`, and `caldril_browser_host.h` for a WebAssembly host |
| `lib/libcaldril_host.so`, `lib/librill_stdhost.a` | on Linux, the Host ABI, and the standard world services (console, file system, clock, arguments) |
| `bin/caldril_host.dll`, `lib/caldril_host.lib`, `lib/rill_stdhost.lib` | the same on Windows, for 64-bit Visual C++ |
| `lib/wasm/` | in the Linux package only, the same for a WebAssembly host, built with Emscripten: the VM, Host ABI and standard-service archives, and the browser host object |
| `lib/cmake/CaldrilHost/` | `find_package(CaldrilHost 5.0 CONFIG REQUIRED PATHS <caldril-system>/bin/sdk)`, versioned by the Host ABI; then link `Caldril::caldril_host` or `Caldril::rill_stdhost`, or under Emscripten call `rill_vm_browser_module` |
| `caldril-sdk.json` | the caldril-system and caldril-vm commits it was built from and whether either tree was modified, the Host ABI version, the Emscripten version on Linux, and every file in the SDK |
| `nuget/Caldril.Hosting.<version>.nupkg` | Caldril.Hosting with the native library of the system it was built on, under `runtimes/<rid>/native`: add `bin/sdk/nuget` as a package source |
| `nuget/Caldril.TypeScript.Frontend`, `Caldril.Backend`, `Caldril.Rmod.Assembler`, `Caldril.Hil`, `Caldril.Shapes`, `Rdpg.Runtime` | the compiler as .NET libraries; reference `Caldril.TypeScript.Frontend` and the rest follow at exact versions |

The Linux libraries are built with GCC 15 and use its C++ runtime, though the Host ABI is C: a
host that links `libcaldril_host.so` or `librill_stdhost.a` builds with GCC 15 or later, so that its
libstdc++ has the symbols they need. GCC 13's does not, and such a link fails.
On Windows, `rill_stdhost.lib` is built in Release with the DLL runtime, so a host that links it builds with
`/MD`, and `caldril_host.dll` goes beside the host's executable.

A program the host runs is compiled with `bin/caldril-compile`, or in process with the compiler packages, and
loads beside `bin/std`. The compiler packages do not carry `std`: a caller passes the `bin/std` of the
same build. Compiler versions include all three revisions as
`<prefix>-g<compiler commit>.rdpg.g<rdpg commit>.shapes.g<shapes commit>`. Packages are built
only from clean caldril-compiler, caldril-shapes and caldril-rdpg trees, so a version always names the source it holds:
`rl run compiler.pack` refuses a modified tree, and `package.build` leaves the compiler packages out
with a warning.
A WebAssembly host configures with Emscripten, finds the package, and calls
`rill_vm_browser_module(my_host my-host createMyHost [verbs…])` on its executable: the extra
arguments name C verbs to export to JavaScript, and link options the host adds after the call
take precedence. The in-tree browser build uses the same function, so the two cannot drift. The
Linux package build produces the WebAssembly SDK; build a host with the Emscripten version
`caldril-sdk.json` records.

## Browser build artifacts

The compiler also targets `browser-wasm`. To build the browser bundle into
`bin/wasm`, install the `wasm-tools` workload once and run:

```powershell
dotnet workload install wasm-tools
pwsh -NoProfile -File .\eng\build-wasm.ps1
```

Then serve it. `npm run dev` starts `eng/serve-wasm.mjs`, a dependency-free
Node static server that serves `bin/wasm` on `http://127.0.0.1:8080` with the
content types WebAssembly and module workers need (`-- --port 9000` moves it,
`-- --root <path>` points it somewhere else). `npm run build` is the build
above, for anyone who would rather stay in one tool. Rebuilding while the
server runs is fine: the page picks the new bundle up on a reload. A Windows
build replaces the whole of `bin`, the bundle included, so build the bundle
after one rather than before.

The bundle holds both halves of the system: the compiler, the VM, a `std`
directory of libraries the page fetches, and a playground page that compiles
TypeScript and runs what it compiled. It must be served over HTTP
rather than opened from disk. One workload covers both, because `wasm-tools`
installs the .NET WebAssembly runtime the compiler needs and the Emscripten
toolchain the C++ VM needs. Pass `-SkipRuntime` to build the compiler alone. On Linux,
`eng/build-wasm.sh` (or `npm run build`, which hands over to it) builds the same
bundle with the workload's Linux packs of the same Emscripten release.

See [`compiler`](components/caldril-compiler/README.md#browser-build) and
[`vm`](components/caldril-vm/README.md#build-for-the-browser) for the two JavaScript APIs. The
browser VM is single-threaded: isolates take turns, and the page supplies standard
input; the VM README says exactly what differs.

The browser targets are deliberately outside `eng/verify-windows.ps1` and
`eng/verify-linux.sh`; `scripts/repo/verify --with-wasm` adds them. The Linux gate still requires the
`wasm-tools` workload, because its package build produces the WebAssembly SDK.

## Checks

Caldril has no hosted CI: checks run locally. `eng/verify-linux.sh` (`rl run repo.verify`)
is the clean-clone gate on Linux and `eng/verify-windows.ps1` on Windows: the registry
and documentation checks, the packaged build, the VM build and CTest, the rdpg, shapes, compiler
and hosting suites, the examples, and on Linux the host SDK. `rl run verify.affected` selects the checks
a change needs.
