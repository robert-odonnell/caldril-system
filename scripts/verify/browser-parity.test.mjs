// The packaged browser VM and the native one print the same bytes for one program, compiled by the packaged caldril-compile.
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';

const bin = fileURLToPath(new URL('../../bin/', import.meta.url));
const exe = process.platform === 'win32' ? '.exe' : '';

const source = `
function mark(n: number): number { console.log(n); return n; }
function argument(tag: number, n: number): number { console.log(tag); return n; }
class A {
  n: number = mark(1);
  constructor(n: number) { this.n = mark(n); }
}
class B extends A {
  k: number = mark(3);
  constructor(n: number) { super(argument(12, n + 1)); this.k = mark(this.n + 2); }
}
class C extends B {
  m: number = mark(5);
  constructor(n: number) { super(argument(11, n)); this.m = mark(this.k + 2); }
}
const base = new C(argument(10, 1));
let value = base.m;
const add = (): void => { value += 1; };
const read = (): number => value;
add();
console.log(read());
value = 20;
console.log(read());
const next = (): number => ++base.m;
console.log(next());
console.log(next());
`;

test('initialization order and closure state agree on native and WASM', async t => {
    const scratch = mkdtempSync(join(tmpdir(), 'caldril-parity-'));
    t.after(() => rmSync(scratch, {recursive: true, force: true}));
    const module = join(scratch, 'program.rmod');
    writeFileSync(join(scratch, 'program.ts'), source);
    const compile = () => {
        execFileSync(join(bin, 'caldril-compile' + exe), ['compile', '--level', '4', join(scratch, 'program.ts'), '--output', module]);
        return readFileSync(module);
    };
    const bytes = compile();
    assert.deepEqual(compile(), bytes, 'deterministic compilation');
    const native = execFileSync(join(bin, 'caldril-run' + exe), [module, '--allow', 'console']);
    assert.deepEqual(native.toString().trim().split(/\r?\n/).map(Number), [10, 11, 12, 1, 2, 3, 4, 5, 6, 7, 20, 7, 8]);

    const {RillRuntime} = await import('../../bin/wasm/caldril-runtime.js');
    const {default: createVM} = await import('../../bin/wasm/caldril-vm.js');
    const vm = await createVM({noInitialRun: true, wasmBinary: readFileSync(join(bin, 'wasm/caldril-vm.wasm'))});
    for (const directory of ['/caldril', '/caldril/std', '/run']) vm.FS.mkdir(directory);
    const result = await new RillRuntime(vm, [], []).run(bytes, {allow: 'console', moduleFiles: []});
    assert.equal(result.exitCode, 0, result.error);
    assert.equal(result.error, '');
    assert.equal(result.output, native.toString().replaceAll('\r\n', '\n'));
});

// spec: TS-ISOLATE-002(1), TS-ISOLATE-009(1), CMP-HIL-007(5)
test('linked isolate literals keep their targets across library and client levels', async t => {
    const scratch = mkdtempSync(join(tmpdir(), 'caldril-isolate-'));
    t.after(() => rmSync(scratch, {recursive: true, force: true}));
    writeFileSync(join(scratch, 'Parts.rproj'), 'module: Parts\nlanguage: typescript\nfiles:\n  lib.ts\n');
    const librarySource = `
        import * as Args from 'caldril:args';
        export function serve(): void {
            console.log(runIsolated(() => request('x'), { grants: [], onRequest: q => q + '1' }));
            if (Args.get(3) === undefined)
                console.log(runIsolated(() => request('y'), { grants: [], onRequest: q => q + '2' }));
        }
    `;
    writeFileSync(join(scratch, 'app.ts'), "import { serve } from 'Parts/lib.ts'; serve();");
    const compile = (input, level, ...args) => {
        const result = spawnSync(join(bin, 'caldril-compile' + exe),
            ['compile', input, '--level', level, ...args],
            {cwd: scratch, encoding: 'utf8'});
        assert.equal(result.status, 0, result.stderr);
    };
    const {RillRuntime} = await import('../../bin/wasm/caldril-runtime.js');
    const {default: createVM} = await import('../../bin/wasm/caldril-vm.js');
    const vm = await createVM({noInitialRun: true, wasmBinary: readFileSync(join(bin, 'wasm/caldril-vm.wasm'))});
    for (const directory of ['/caldril', '/caldril/std', '/run']) vm.FS.mkdir(directory);
    const runtime = new RillRuntime(vm, [], []);
    const allow = ['console', 'args', 'spawn'];
    // CMP-HIL-007(4). Linking consumes just the object. The VM receives
    // one executable image with both closure targets and their environments.
    for (const library of ['2', '4']) {
        writeFileSync(join(scratch, 'lib.ts'), librarySource);
        compile('Parts.rproj', library);
        const object = readFileSync(join(scratch, 'Parts.rhil'));
        assert.equal(object.toString('ascii', 0, 4), 'RHIL');
        compile('Parts.rproj', library);
        assert.deepEqual(readFileSync(join(scratch, 'Parts.rhil')), object);
        rmSync(join(scratch, 'lib.ts'));
        for (const client of ['2', '4']) {
            compile('app.ts', client, '-r', 'Parts.rhil');
            const app = join(scratch, 'app.rmod');
            const native = execFileSync(join(bin, 'caldril-run' + exe),
                [app, ...allow.flatMap(service => ['--allow', service])]);
            assert.equal(native.toString().replaceAll('\r\n', '\n'), 'x1\ny2\n');
            const result = await runtime.run(readFileSync(app), {allow, moduleFiles: []});
            assert.equal(result.exitCode, 0, result.error);
            assert.equal(result.output, 'x1\ny2\n');
        }
    }
});
