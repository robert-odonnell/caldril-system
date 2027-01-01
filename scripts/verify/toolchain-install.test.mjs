// node --test scripts/verify/toolchain-install.test.mjs (after package.build)
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {copyFileSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync,
    readlinkSync, rmSync, symlinkSync, unlinkSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import test from 'node:test';
import {install, point} from '../toolchain/install.mjs';

const root = resolve(import.meta.dirname, '../..');
const windows = process.platform === 'win32';
const first = '1'.repeat(40);
const second = '2'.repeat(40);
const verify = () => {};

function temporary(t) {
    const scratch = join(root, '.scratch');
    mkdirSync(scratch, {recursive: true});
    const dir = mkdtempSync(join(scratch, 'toolchain install-'));
    t.after(() => rmSync(dir, {recursive: true, force: true}));
    return dir;
}

// CMP-DRIVER-008(8)
test('install, repeat, fail before switching, upgrade, preserve foreign files on uninstall', t => {
    const dir = temporary(t);
    const source = join(dir, 'package');
    const prefix = join(dir, 'prefix');
    const home = join(prefix, 'share/caldril');
    const current = join(home, 'current');
    const active = () => windows ? readFileSync(current, 'utf8') : readlinkSync(current);
    const tools = ['caldril-compile', 'caldril-run', 'caldril-disassemble', 'caldril-debug', 'caldril-index', 'caldril-trace'];
    const command = tool => join(prefix, 'bin', tool + (windows ? '.cmd' : ''));
    const foreign = command('caldril-trace');
    mkdirSync(join(prefix, 'bin'), {recursive: true});
    writeFileSync(foreign, 'foreign');
    const log = t.mock.method(console, 'log');
    const messages = () => log.mock.calls.map(call => call.arguments[0]);
    const publish = commit => install(prefix, commit, () => {
        assert.equal(messages().at(-1), `Installing Caldril ${commit} in ${join(home, commit)}. A Release build takes several minutes.`);
        return source;
    }, verify);
    const reuse = commit => {
        log.mock.resetCalls();
        install(prefix, commit, () => assert.fail('unexpected build'), verify);
        return messages()[0];
    };
    assert.throws(() => publish(first), /bin[/\\]caldril-trace/);
    assert.equal(readFileSync(foreign, 'utf8'), 'foreign');
    assert.ok(!lstatSync(command('caldril-compile'), {throwIfNoEntry: false}));
    unlinkSync(foreign);
    if (!windows) {
        symlinkSync('some-other-package', foreign);
        assert.throws(() => publish(first), /bin\/caldril-trace/);
        assert.equal(readlinkSync(foreign), 'some-other-package');
        unlinkSync(foreign);
    }

    mkdirSync(join(source, 'std'), {recursive: true});
    mkdirSync(join(source, 'typescript/caldril/Caldril.TypeScript.Runtime'), {recursive: true});
    for (const tool of tools) writeFileSync(join(source, tool + (windows ? '.exe' : '')), tool);
    writeFileSync(join(source, windows ? 'caldril_host.dll' : 'libcaldril_host.so'), 'host');
    writeFileSync(join(source, 'typescript/lib.es5.d.ts'), 'types');
    const runtime = join(source, 'std/Caldril.TypeScript.Runtime.rhil');
    writeFileSync(runtime, 'one');
    assert.throws(() => publish(first), /lib\.profile\.d\.ts/);
    writeFileSync(join(source, 'typescript/caldril/lib.profile.d.ts'), 'profile');
    assert.throws(() => publish(first), /console\.ts/);
    writeFileSync(join(source, 'typescript/caldril/Caldril.TypeScript.Runtime/console.ts'), 'runtime');
    log.mock.resetCalls();
    publish(first);
    assert.equal(readFileSync(join(home, first, 'typescript/caldril/Caldril.TypeScript.Runtime/console.ts'), 'utf8'), 'runtime');
    assert.ok(messages()[1].startsWith(`Installed Caldril ${first} in ${join(home, first)}.`));
    assert.equal(active(), first);
    for (const tool of tools) assert.ok(existsSync(command(tool)));
    assert.throws(() => install(prefix, second, () => { throw new Error('build failed'); }, verify), /build failed/);
    assert.equal(active(), first);
    unlinkSync(runtime);
    const unchanged = `Caldril ${first} is already installed and current. Nothing was built.`;
    assert.ok(reuse(first).startsWith(unchanged));
    assert.ok(!messages()[0].includes('Restored'));
    unlinkSync(command('caldril-compile'));
    assert.ok(reuse(first).startsWith(`${unchanged} Restored missing command links: ${command('caldril-compile')}.`));
    assert.ok(existsSync(command('caldril-compile')));
    assert.throws(() => publish(second), /Missing package file/);
    writeFileSync(runtime, 'two');
    assert.throws(() => install(prefix, second, () => source, () => { throw new Error('dirty'); }), /dirty/);
    assert.equal(active(), first);
    assert.ok(!existsSync(join(home, second)));
    publish(second);
    assert.equal(active(), second);
    const latest = join(home, 'latest', 'std/Caldril.TypeScript.Runtime.rhil');
    if (windows) assert.equal(readFileSync(latest, 'utf8'), 'two');
    assert.ok(reuse(first).startsWith(`Switched to Caldril ${first} without building.`));
    assert.equal(active(), first);
    if (windows) assert.equal(readFileSync(latest, 'utf8'), 'one');
    assert.equal(readFileSync(join(home, first, 'std/Caldril.TypeScript.Runtime.rhil'), 'utf8'), 'one');

    unlinkSync(foreign);
    writeFileSync(foreign, 'replacement');
    const extra = join(home, first, 'std/notes');
    writeFileSync(extra, 'keep');
    assert.throws(() => publish(first), /bin[/\\]caldril-trace/);
    const uninstall = (...flags) => spawnSync('rl', ['run', 'toolchain.uninstall', ...flags, '--', '--prefix', prefix],
        {cwd: root, encoding: 'utf8', input: ''});
    const refused = uninstall();
    assert.notEqual(refused.status, 0);
    assert.match(refused.stderr, /pass --yes/);
    assert.equal(active(), first);
    const removed = uninstall('--yes');
    assert.equal(removed.status, 0, removed.stderr);
    assert.ok(removed.stdout.includes(`Removed 5 Caldril commands and 2 versions from ${prefix}.`));
    assert.ok(removed.stdout.includes(`Kept files the installer did not create: ${foreign}, ${extra}`));
    assert.ok(!existsSync(join(home, second)));
    const empty = uninstall('--yes');
    assert.equal(empty.status, 0, empty.stderr);
    assert.ok(empty.stdout.includes(`No Caldril toolchain is installed under ${prefix}.`));
    assert.equal(readFileSync(foreign, 'utf8'), 'replacement');
    assert.equal(readFileSync(extra, 'utf8'), 'keep');
    assert.ok(!existsSync(join(home, second)));
    for (const path of [command('caldril-run'), current, join(home, 'latest')]) assert.ok(!lstatSync(path, {throwIfNoEntry: false}));
});

// CMP-DRIVER-008(9)
test('the directory link follows the version and leaves the versions alone', t => {
    const dir = temporary(t);
    const link = join(dir, 'latest');
    for (const name of ['one', 'two']) {
        mkdirSync(join(dir, name));
        writeFileSync(join(dir, name, 'caldril-compile.exe'), name);
    }
    for (const name of ['one', 'one', 'two']) {
        point(link, join(dir, name));
        assert.equal(readFileSync(join(link, 'caldril-compile.exe'), 'utf8'), name);
    }
    assert.equal(readFileSync(join(dir, 'one/caldril-compile.exe'), 'utf8'), 'one');
    assert.ok(lstatSync(link).isSymbolicLink());
});

// spec: CMP-DRIVER-008(1), VM-DIAG-009(1), VM-LOAD-012
test('linked applications stand alone and VM dependencies still follow the module search path', t => {
    const dir = temporary(t);
    const bin = join(root, 'bin');
    const exe = tool => tool + (windows ? '.exe' : '');
    const direct = join(bin, exe('caldril-run'));
    const link = join(dir, exe('caldril-run'));
    const runtime = 'Caldril.TypeScript.Runtime.rhil';
    const cwd = join(dir, 'caller');
    mkdirSync(cwd);
    const run = (file, ...args) => spawnSync(file, args, {cwd, encoding: 'utf8'});
    const compile = (...args) => {
        const built = spawnSync(join(bin, exe('caldril-compile')), ['compile', ...args], {cwd: dir, encoding: 'utf8'});
        assert.equal(built.status, 0, built.stderr);
    };
    const program = join(dir, 'familytree.rmod');
    copyFileSync(join(root, 'examples/familytree.ts'), join(dir, 'familytree.ts'));
    compile('familytree.ts', '--level', '4');
    // Runtime object files are compile-time inputs only.
    writeFileSync(join(dir, runtime), 'planted');
    const args = [program, '--allow', 'all'];
    const result = run(direct, ...args);
    assert.equal(result.status, 0, result.stderr);
    assert.match(result.stdout, /people: 6/);
    if (!windows) {
        symlinkSync(direct, link);
        assert.equal(run(link, ...args).stdout, result.stdout);
    }
    unlinkSync(join(dir, runtime));

    // Both the application library and the runtime become part of the image.
    writeFileSync(join(dir, 'Greeter.rproj'), 'module: Greeter\nlanguage: typescript\nfiles:\n  greet.ts\n');
    writeFileSync(join(dir, 'greet.ts'), "export function greet(): string { return 'hello Caldril'; }");
    writeFileSync(join(dir, 'app.ts'), "import { greet } from 'Greeter/greet.ts'; console.log(greet());");
    compile('Greeter.rproj', '--level', '4');
    compile('app.ts', '--level', '4', '--reference', 'Greeter.rhil');
    unlinkSync(join(dir, 'Greeter.rhil'));
    const sibling = run(direct, join(dir, 'app.rmod'), '--allow', 'console');
    assert.equal(sibling.status, 0, sibling.stderr);
    assert.equal(sibling.stdout.trim(), 'hello Caldril');

    // A relocated VM runs the linked program without any std directory.
    const bare = join(dir, 'bare');
    mkdirSync(bare);
    const host = windows ? 'caldril_host.dll' : 'libcaldril_host.so';
    copyFileSync(direct, join(bare, exe('caldril-run')));
    copyFileSync(join(bin, host), join(bare, host));
    const relocated = join(bare, exe('caldril-run'));
    assert.equal(run(relocated, ...args).stdout, result.stdout);
    assert.equal(run(relocated, join(dir, 'app.rmod'), '--allow', 'console').stdout, sibling.stdout);

    // The VM also supports modules with real runtime dependencies. The
    // graph fixture imports Std, which in turn imports Prelude.
    const vm = join(root, 'components/caldril-vm');
    const graph = join(dir, 'graph.rmod');
    copyFileSync(join(vm, 'hosting/dotnet/Caldril.Hosting.Tests/Programs/graph.rmod'), graph);
    const std = 'Std.rmod';
    for (const name of [std, 'Prelude.rmod'])
        copyFileSync(join(vm, 'tests/fuzz/seeds/lib', name), join(cwd, name));
    const graphArgs = [graph, '--allow', 'all'];
    const absent = run(relocated, ...graphArgs);
    assert.equal(absent.status, 1);
    assert.ok(absent.stderr.includes(`module search: '${join(bare, 'std')}' '${dir}'`), absent.stderr);
    assert.equal(run(relocated, ...graphArgs, '--module-path', cwd).status, 33);

    const other = join(dir, 'other');
    mkdirSync(other);
    const explicit = [...graphArgs, '--module-path', other];
    const missing = run(relocated, ...explicit, '--module-path', bare);
    assert.equal(missing.status, 1);
    assert.ok(missing.stderr.includes(`module search: '${other}' '${bare}' '${dir}'`), missing.stderr);

    // An empty explicit directory falls back to the sibling, but a bad
    // provider in the first directory must fail without a retry.
    for (const name of [std, 'Prelude.rmod']) copyFileSync(join(cwd, name), join(dir, name));
    assert.equal(run(relocated, ...explicit).status, 33);
    writeFileSync(join(other, std), 'invalid');
    const invalid = run(relocated, ...explicit);
    assert.equal(invalid.status, 1);
    assert.ok(invalid.stderr.includes(join(other, std)), invalid.stderr);
    copyFileSync(join(cwd, std), join(other, std));
    copyFileSync(join(cwd, 'Prelude.rmod'), join(other, 'Prelude.rmod'));
    assert.equal(run(relocated, ...explicit).status, 33);

    // Change only the expected digest in the entry's DEPENDENCY_DIGESTS section.
    const bytes = readFileSync(graph);
    for (let i = 0, pos = bytes.readUInt32LE(12); i < bytes.readUInt32LE(8); i++, pos += 12) {
        if (bytes.readUInt32LE(pos) === 23) bytes[bytes.readUInt32LE(pos + 4) + 10] ^= 1;
    }
    writeFileSync(graph, bytes);
    const stale = run(relocated, ...graphArgs);
    assert.equal(stale.status, 1);
    assert.match(stale.stderr, /ImportDigestMismatch/);
    assert.ok(stale.stderr.includes(join(dir, std)), stale.stderr);
});
