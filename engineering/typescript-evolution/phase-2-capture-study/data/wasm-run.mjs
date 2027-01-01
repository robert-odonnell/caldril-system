// Runs one .rmod on the browser (wasm) VM under Node, using the packaged bin/wasm runtime unmodified.
import { readFile } from "node:fs/promises";
const root = (process.env.RILL_BIN ?? "/work/investigations/caldril-ts-evolution-20261126/capture-study/caldril-proto/bin") + "/wasm/";
const { RillRuntime } = await import(root + "caldril-runtime.js");
const createRillVm = (await import(root + "caldril-vm.js")).default;
const err = [];
const vm = await createRillVm({ noInitialRun: true, wasmBinary: await readFile(root + "caldril-vm.wasm"), print: () => {}, printErr: (l) => err.push(l),
  // Capture study: forward the cell-boundary switches (RILL_CELL_*) to the VM's environment.
  preRun: [(m) => { for (const [k, v] of Object.entries(process.env)) if (k.startsWith("RILL_CELL_") && m.ENV) m.ENV[k] = v; }] });
for (const d of ["/caldril", "/caldril/std", "/run"]) vm.FS.mkdir(d);
for (const n of ["Std.rmod", "Prelude.rmod"]) vm.FS.writeFile(`/caldril/std/${n}`, await readFile(root + "std/" + n));
const runtime = new RillRuntime(vm, [], err);
// Output is streamed as the program writes it, so a run that hangs and is killed still shows what it printed.
const r = await runtime.run(new Uint8Array(await readFile(process.argv[2])), { allow: "console", onOutput: (text) => process.stdout.write(text) });
if (r.error) process.stderr.write(r.error + "\n");
process.exit(r.exitCode);
