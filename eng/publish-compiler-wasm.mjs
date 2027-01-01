// Package the browser-wasm compiler (caldril-browser) from a built bundle as a
// self-describing, npm-style directory: the .NET framework files its boot
// configuration names (each with a .br), caldril-compiler.js and its type
// declarations, the toolchain (the runtime library and the lazy HIL declarations),
// package.json and manifest.json. The package is assembled in a staging
// directory, loaded in a fresh Node process and made to compile a program; only a package that passes replaces the output.
//
//   node eng/publish-compiler-wasm.mjs [--bundle bin/wasm] [--out DIR] [--tarball]
//   node eng/publish-compiler-wasm.mjs --smoke DIR     (the check alone, on a package)
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';
import { brotliCompressSync, brotliDecompressSync, constants } from 'node:zlib';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const sha256 = bytes => createHash('sha256').update(bytes).digest('hex');
const declarations = 'std/TypeScript.declarations';
const MANIFEST_SCHEMA = 'caldril-compiler-wasm';
const { values } = parseArgs({ options: {
  bundle: { type: 'string', default: join(root, 'bin/wasm') },
  out: { type: 'string', default: join(root, 'artifacts/packages/caldril-compiler-wasm') },
  tarball: { type: 'boolean', default: false },
  smoke: { type: 'string' },
  help: { type: 'boolean', default: false },
} });

if (values.help) {
  console.log('node eng/publish-compiler-wasm.mjs [--bundle bin/wasm] [--out artifacts/packages/caldril-compiler-wasm] [--tarball]');
  console.log('node eng/publish-compiler-wasm.mjs --smoke <package directory>');
  process.exit(0);
}

if (values.smoke) {
  const result = await smoke(resolve(values.smoke));
  console.log(JSON.stringify(result));
  process.exit(0);
}

const bundle = resolve(values.bundle);
const out = resolve(values.out);
if (!out.startsWith(root + '/') && !out.startsWith(root + '\\'))
  throw new Error(`refusing to replace '${out}', which is outside the repository`);
const framework = join(bundle, '_framework');
const bootPath = join(framework, 'dotnet.boot.js');
if (!existsSync(bootPath)) throw new Error(`no browser bundle at ${bundle}: build it first (rl run wasm.build)`);

// The boot configuration is a JSON object between markers in dotnet.boot.js.
// Exactly the files it names are shipped, with the loader and the boot file
// themselves, so a stale or fingerprinted leftover in the bundle never is.
const bootText = readFileSync(bootPath, 'utf8');
const bootJson = /\/\*json-start\*\/([\s\S]*)\/\*json-end\*\//.exec(bootText)?.[1];
if (!bootJson) throw new Error(`${bootPath} has no /*json-start*/ ... /*json-end*/ configuration`);
const boot = JSON.parse(bootJson);
const named = new Set(['dotnet.js', 'dotnet.boot.js']);
for (const resources of Object.values(boot.resources ?? {}))
  if (Array.isArray(resources)) for (const resource of resources) if (resource?.name) named.add(resource.name);
const frameworkFiles = [...named].sort();
for (const name of frameworkFiles)
  if (!existsSync(join(framework, name))) throw new Error(`the boot configuration names ${name}, which the bundle lacks`);

const browserTool = join(root, 'components/caldril-compiler/src/csharp/tools/caldril-browser');
const template = JSON.parse(readFileSync(join(browserTool, 'package/package.json'), 'utf8'));
const git = (...args) => spawnSync('git', args, { cwd: root, encoding: 'utf8' });
const commit = git('rev-parse', 'HEAD').stdout.trim();
if (!/^[0-9a-f]{40}$/.test(commit)) throw new Error('could not read the caldril-system commit');
const dirty = git('status', '--porcelain', '--untracked-files=no').stdout.trim().length > 0;
const version = `${template.version}-dev.${commit.slice(0, 12)}${dirty ? '.dirty' : ''}`;
const dotnetSdk = spawnSync('dotnet', ['--version'], { cwd: join(root, 'components/caldril-compiler'), encoding: 'utf8' }).stdout.trim();

const staging = `${out}.staging-${process.pid}`;
rmSync(staging, { recursive: true, force: true });
const copies = [
  ...frameworkFiles.map(name => [join(framework, name), `_framework/${name}`]),
  [join(bundle, 'caldril-compiler.js'), 'caldril-compiler.js'],
  [join(browserTool, 'package/caldril-compiler.d.ts'), 'caldril-compiler.d.ts'],
  [join(bundle, 'std/Caldril.TypeScript.Runtime.rhil'), 'std/Caldril.TypeScript.Runtime.rhil'],
  [join(bundle, declarations), declarations],
  [join(bundle, 'THIRD-PARTY-NOTICES.md'), 'THIRD-PARTY-NOTICES.md'],
];
for (const [from, to] of copies) {
  mkdirSync(dirname(join(staging, to)), { recursive: true });
  copyFileSync(from, join(staging, to));
}
// A server that negotiates Content-Encoding can serve these in place of the
// framework and declaration files; the files themselves stay, for one that does not.
for (const path of [...frameworkFiles.map(name => `_framework/${name}`), 'std/Caldril.TypeScript.Runtime.rhil', declarations]) {
  const bytes = readFileSync(join(staging, path));
  writeFileSync(join(staging, path + '.br'),
    brotliCompressSync(bytes, { params: { [constants.BROTLI_PARAM_QUALITY]: 11, [constants.BROTLI_PARAM_SIZE_HINT]: bytes.length } }));
}
const packageJson = { ...template, version };
writeFileSync(join(staging, 'package.json'), JSON.stringify(packageJson, null, 2) + '\n');

// The smoke test reports the RMOD format the compiler actually wrote.
const check = spawnSync(process.execPath, [fileURLToPath(import.meta.url), '--smoke', staging], { encoding: 'utf8' });
if (check.status !== 0) {
  process.stderr.write(check.stdout + check.stderr);
  rmSync(staging, { recursive: true, force: true });
  throw new Error('the packaged compiler failed its smoke test; nothing was published');
}
const result = JSON.parse(check.stdout.trim().split('\n').at(-1));

const files = listFiles(staging).map(path => {
  const bytes = readFileSync(join(staging, path));
  return { path, size: bytes.length, sha256: sha256(bytes) };
});
const manifest = {
  schema: MANIFEST_SCHEMA,
  schemaVersion: 1,
  name: template.name,
  version,
  commit,
  dirty,
  entry: 'caldril-compiler.js',
  types: 'caldril-compiler.d.ts',
  toolchain: { typeScriptRuntime: 'std/Caldril.TypeScript.Runtime.rhil', typeScriptDeclarations: declarations },
  formats: { rmod: result.rmodVersion, rhil: result.rhilVersion },
  runtime: { dotnetSdk, mainAssembly: boot.mainAssemblyName, bootConfig: '_framework/dotnet.boot.js' },
  files,
};
writeFileSync(join(staging, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');

rmSync(out, { recursive: true, force: true });
mkdirSync(dirname(out), { recursive: true });
renameSync(staging, out);

const raw = files.filter(file => !file.path.endsWith('.br')).reduce((sum, file) => sum + file.size, 0);
const brotli = files.reduce((sum, file) => sum + (file.path.endsWith('.br') ? file.size
  : files.some(other => other.path === file.path + '.br') ? 0 : brotliCompressSync(readFileSync(join(out, file.path))).length), 0);
console.log(`Published ${template.name}@${version} to ${out}`);
console.log(`  ${files.length} files; ${mb(raw)} raw, ${mb(brotli)} as served with brotli (${files.filter(file => file.path.endsWith('.br')).length} .br files)`);
console.log(`  smoke test: cold load ${result.loadMs} ms; compile ${result.compileMs} ms; RMOD v${result.rmodVersion}; rss ${mb(result.rss)}`);

if (values.tarball) {
  const packed = spawnSync('npm', ['pack', out, '--pack-destination', dirname(out), '--json'], { encoding: 'utf8' });
  if (packed.status !== 0) throw new Error(`npm pack failed: ${packed.stderr}`);
  const [{ filename }] = JSON.parse(packed.stdout);
  console.log(`  tarball: ${join(dirname(out), filename)}`);
}

function listFiles(directory) {
  const found = [];
  (function visit(path) {
    for (const entry of readdirSync(path, { withFileTypes: true })) {
      const full = join(path, entry.name);
      if (entry.isDirectory()) visit(full);
      else found.push(relative(directory, full).replaceAll('\\', '/'));
    }
  })(directory);
  return found.sort();
}

function mb(bytes) {
  return `${(bytes / 1048576).toFixed(2)} MB`;
}

// Load the package as a consumer would and compile a program. Node's fetch refuses file: URLs, which caldril-compiler.js uses for
// the toolchain, so they are read from disk here; a page fetches them over HTTP.
async function smoke(directory) {
  const fetchOver = globalThis.fetch;
  globalThis.fetch = async (url, ...rest) => {
    const target = new URL(url);
    return target.protocol === 'file:' ? new Response(await readFile(target)) : fetchOver(url, ...rest);
  };
  if (!statSync(join(directory, 'caldril-compiler.js')).isFile()) throw new Error('no caldril-compiler.js');
  const started = performance.now();
  const { loadRillCompiler } = await import(pathToFileURL(join(directory, 'caldril-compiler.js')).href);
  const compiler = await loadRillCompiler();
  const loadMs = Math.round(performance.now() - started);

  const { value: smoke, ms: compileMs } = await timed(() => compiler.compile('console.log("hello".slice(1));', { moduleName: 'Smoke' }));
  const magic = smoke.module && new TextDecoder().decode(smoke.module.subarray(0, 4));
  if (smoke.exitCode !== 0 || magic !== 'RMOD')
    throw new Error(`the smoke program did not compile (exit ${smoke.exitCode}): ${smoke.error}`);
  // spec: CMP-HIL-001(1,5). Check both served forms and exercise the trimmed driver.
  const packed = readFileSync(join(directory, declarations));
  if (!brotliDecompressSync(readFileSync(join(directory, declarations + '.br'))).equals(packed))
    throw new Error('Brotli declarations differ from the raw pack');
  // --smoke also checks the index when rechecking a published package.
  const index = join(directory, 'manifest.json');
  if (existsSync(index)) {
    const manifest = JSON.parse(readFileSync(index, 'utf8'));
    if (manifest.toolchain.typeScriptDeclarations !== declarations)
      throw new Error('manifest does not identify the HIL declarations');
    for (const path of [declarations, declarations + '.br', 'std/Caldril.TypeScript.Runtime.rhil', 'std/Caldril.TypeScript.Runtime.rhil.br']) {
      const file = manifest.files.find(file => file.path === path);
      const bytes = readFileSync(join(directory, path));
      if (file?.size !== bytes.length || file.sha256 !== sha256(bytes))
        throw new Error(`manifest does not match ${path}`);
    }
  }
  const hil = await compiler.compile('console.log("hello".slice(1));', { moduleName: 'HilSmoke', level: 4 });
  if (hil.exitCode !== 0 || !hil.module) throw new Error(`HIL smoke failed: ${hil.error}`);
  const refusedLevel = await compiler.compile('var n = 1;', { level: 3 });
  if (refusedLevel.module || !refusedLevel.error.includes('not in Caldril'))
    throw new Error('trimmed compiler must retain level refusals');
  compiler.writeText('/caldril/Inspect.ts', "import type {RunValues} from './Args.ts'; export default async function make(args?: RunValues): Promise<number> { return 7; }");
  // A TypeScript project lists only .ts files; the closure check needs one local import.
  compiler.writeText('/caldril/Args.ts', 'export class RunValues { readonly count: number = 0; }');
  compiler.writeText('/caldril/Inspect.rproj', 'module: Inspect\nfiles:\n  Inspect.ts\n  Args.ts\n');
  const inspection = await compiler.inspect(['compile', '--level', '4', '/caldril/Inspect.rproj']);
  const part = inspection.sources.find(source => source.path === '/caldril/Inspect.ts');
  if (inspection.exitCode !== 0 || !part?.defaultExport || part.defaultName !== 'Inspect.ts.make' ||
      Object.hasOwn(part, 'generators') || part.closure.join(',') !== '/caldril/Inspect.ts,/caldril/Args.ts' ||
      compiler.exists('/caldril/Inspect.rhil') || compiler.exists('/caldril/Inspect.rmod'))
    throw new Error(`inspection smoke failed: ${JSON.stringify(inspection)}`);
  compiler.writeText('/caldril/Inspect.ts', 'export default function broken(): void { missing(); }');
  const failure = await compiler.inspect(['compile', '--level', '4', '/caldril/Inspect.rproj']);
  if (failure.exitCode === 0 || !failure.sources.find(source => source.path === '/caldril/Inspect.ts')?.diagnostics.length)
    throw new Error('inspection must retain source metadata and diagnostics on failure');
  compiler.writeText('/caldril/Inspect.ts', 'export default function valid(): number { return 7; }');
  const selected = await compiler.run(['compile', '--level', '4', '/caldril/Inspect.rproj', '--generator', '{"source":"/caldril/Inspect.ts","export":"default"}']);
  if (selected.exitCode === 0) throw new Error('core compiler accepted retired product selector');
  const library = await compiler.run(['compile', '/caldril/Inspect.rproj', '-o', '/caldril/Inspect.rhil']);
  const bytes = compiler.readBytes('/caldril/Inspect.rhil');
  if (library.exitCode !== 0 || !bytes || String.fromCharCode(...bytes.subarray(0, 4)) !== 'RHIL' ||
      compiler.exists('/caldril/Inspect.rmod'))
    throw new Error(`library publication failed: ${library.error}`);
  const rhilVersion = new DataView(bytes.buffer, bytes.byteOffset, 8).getUint32(4, true);
  const host = await compiler.run(['link', '--host', 'Inspect', '--entry', 'Inspect.ts.default',
      '-r', '/caldril/Inspect.rhil', '-o', '/caldril/Host.rmod']);
  if (host.exitCode !== 0 || !compiler.exists('/caldril/Host.rmod'))
    throw new Error(`host link failed: ${host.error}`);
  compiler.writeBytes('/caldril/Bad.rhil', bytes.slice(0, -1));
  const refused = await compiler.run(['link', '--host', 'Inspect', '-r', '/caldril/Bad.rhil', '-o', '/caldril/Bad.rmod']);
  if (refused.exitCode === 0 || compiler.exists('/caldril/Bad.rmod'))
    throw new Error('a truncated HIL library was accepted');
  const header = new DataView(smoke.module.buffer, smoke.module.byteOffset, 8);
  return { loadMs, compileMs, rhilVersion, rmodVersion: header.getUint16(4, true), rss: process.memoryUsage().rss };
}

async function timed(action) {
  const started = performance.now();
  const value = await action();
  return { value, ms: Math.round(performance.now() - started) };
}
