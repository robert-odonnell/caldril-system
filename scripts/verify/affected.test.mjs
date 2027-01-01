import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtempSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {changedPaths, checks, command, execute, map, programs, root, ruleFor, select, testClasses} from './affected.mjs';
import {inventory} from './parity.mjs';

const sorted = items => [...items].sort();
const docs = ['ids.check'];
const ts = ['compiler.build', 'vm.build', 'compiler.test[typescript]', 'compiler.test[corpus]'];
const browser = ['package.build', 'wasm.build', 'wasm.test'];
const fixture = (files, expected) => assert.deepEqual(sorted(select(files).keys()), sorted(expected));

test('documentation and a rename tool change each select only their own checks', () => {
    fixture(['spec/new.html', 'CLAUDE.md', '.kn/links.html'], docs);
    fixture(['components/caldril-compiler/src/csharp/tools/Caldril.ModuleGuard/ContractProjection.cs'], ['compiler.build', 'compiler.test[guard]']);
    fixture([], []);
});

test('a document anywhere selects the documentation checks, even under a more specific rule', () => {
    // Rules are first-match, so a specific area can narrow its checks; documents keep a rule of
    // its own for paths no area claims. Documentation is cross-cutting, so an additional rule
    // also applies it under every area.
    for (const file of ['LICENSE', 'components/caldril-compiler/LICENSE', 'eng/fixtures/source-sections/README.html', 'examples/familytree/README.html', 'components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/docs/typescript-subset.md', 'components/caldril-vm/HARDENING.md']) {
        const selected = select([file]);
        for (const key of docs) assert.ok(selected.has(key), file + ' selects ' + key);
    }
});

test('the embedding pin, its sources and the system launcher select the embedding build', () => {
    for (const path of ['components/caldril-embedding', 'components/caldril-embedding/native/src/embed.cpp',
        'components/caldril-embedding/Caldril/Caldril.csproj', 'scripts/embedding/build.ps1'])
        fixture([path], ['embedding.build']);
});

test('the runtime library reaches its transitive consumers and cross-VM checks', () => {
    const reached = [...ts, ...browser, 'vm.test', 'vm.fuzz-seeds', 'hosting.build', 'hosting.test',
        'examples.test', 'compiler.test[rmod]', 'compiler.test[compiler]', 'compiler.test[backend]', 'compiler.test[guard]',
        'native-wasm.parity'];
    fixture(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/array.ts'], reached);
    fixture(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Runtime/RuntimeLibrary.cs'], [...reached]);
});

test('compiler, grammar, browser, examples, TypeScript programs and registry have distinct impacts', () => {
    fixture(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Checking/Types.cs'], [...ts]);
    fixture(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Manifest/ProjectManifest.cs'], [...ts, ...browser, 'examples.test',
        'compiler.test[compiler]', 'compiler.test[backend]']);
    fixture(['components/caldril-vm/tests/browser/filesystem-wasm.test.mjs'], browser);
    assert.deepEqual(command('wasm.build', select(['components/caldril-vm/tests/browser/a'])).argv, ['rl', 'run', 'wasm.build']);
    assert.deepEqual(command('wasm.build', select(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/array.ts'])).argv, ['rl', 'run', 'wasm.build', '--test']);
    fixture(['components/caldril-rdpg/Rdpg.Core.Tests/GenerationTests.cs'], ['rdpg.build', 'rdpg.test']);
    fixture(['components/caldril-shapes'], ['shapes.build', 'shapes.test']);
    fixture(['examples/familytree.ts'], [...browser, 'examples.test']);
    fixture(['components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Programs/demo/main.ts'], ['compiler.build', 'vm.build', 'compiler.test[corpus]']);
    fixture(['scripts/registry.json'], ['repo.validate-registry', 'verify.selector']);
    fixture(['components/caldril-compiler/grammar/TypeScript.ebnf'], [...ts, 'rdpg.test', 'rdpg.build', 'compiler.test[grammarcheck]', 'compiler.test[compiler]', 'compiler.test[backend]']);
    for (const path of ['Caldril.Backend', 'Caldril.Rmod.Assembler'])
        fixture(['components/caldril-compiler/src/csharp/' + path + '/Emit.cs'], [...ts, ...browser, 'compiler.test[compiler]',
            'compiler.test[backend]', 'compiler.test[rmod]', 'compiler.test[guard]', 'examples.test', 'native-wasm.parity']);
    fixture(['components/caldril-compiler/tests/Caldril.Backend.Tests/IrVerifierTests.cs'], ['compiler.build', 'vm.build', 'compiler.test[backend]']);
});

test('the intrinsic table and each copy of it, and the host SDK, select the check that compares or builds them', () => {
    const everyday = file => select([file], false, true);
    const copies = readFileSync(new URL('scripts/intrinsics/generate.cs', root), 'utf8').match(/components\/[\w./-]+\.(?:h|cs|json|d\.ts)(?=[" ])/g);
    assert.ok(copies.includes('components/caldril-contracts/intrinsics.json') && copies.includes('components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Library/lib.profile.d.ts'));
    for (const file of [...copies, 'components/caldril-vm/src/runtime/vm/intrinsics/array_intrinsics.h', 'scripts/intrinsics/generate.cs'])
        assert.ok(everyday(file).has('intrinsics.check'), file);
    for (const file of ['eng/fixtures/wasm-sdk/CMakeLists.txt', 'components/caldril-vm/sdk/CaldrilHostConfig.cmake', 'components/caldril-vm/include/caldril/caldril_host.h'])
        for (const key of ['sdk.test', 'package.build']) assert.ok(everyday(file).has(key), file + ' selects ' + key);
    for (const key of ['intrinsics.check', 'sdk.test'])
        assert.ok(!everyday('components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Checking/Types.cs').has(key), key);
});

test('the everyday selection leaves the weekly checks for later, unless nothing else covers a file', () => {
    const everyday = files => select(files, false, true);
    const frontend = everyday(['components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Checking/Types.cs']);
    assert.deepEqual(sorted(frontend.keys()), sorted(['compiler.build', 'vm.build', 'compiler.test[typescript]']));
    assert.deepEqual([...frontend.later], ['compiler.test[corpus]']);
    const backend = everyday(['components/caldril-compiler/src/csharp/Caldril.Backend/Emit.cs']);
    for (const id of map.weekly) assert.ok(!backend.has(id), id);
    assert.ok(!backend.has('package.build') && !backend.has('wasm.build'));
    assert.deepEqual(sorted(everyday(['components/caldril-vm/tests/browser/filesystem-wasm.test.mjs']).keys()), sorted(browser));
    assert.equal(everyday(['components/caldril-vm/hosting/dotnet/Host.cs']).has('hosting.test'), true);
});

test('a compiler change runs the test classes that go with its sources', () => {
    const source = 'src/csharp/Caldril.TypeScript.Frontend/Lowering/Lowerer.Timers.cs';
    const commits = [[source, 'tests/Caldril.TypeScript.Frontend.Tests/TimerTests.cs'], ['src/other.cs', 'tests/Caldril.TypeScript.Frontend.Tests/JsonTests.cs'],
        [source, 'tests/Caldril.TypeScript.Frontend.Tests/GoneTests.cs']];
    const classes = files => testClasses(files.map(file => 'components/caldril-compiler/' + file), commits, path => !path.includes('Gone'));
    assert.deepEqual(classes([source]), sorted([...map.core, 'TimerTests']));
    assert.deepEqual(classes(['tests/Caldril.TypeScript.Frontend.Tests/Checking/NativeSafetyTests.Await.cs']), sorted([...map.core, 'NativeSafetyTests']));
    for (const shared of ['tests/TestGate.cs', 'tests/Caldril.TypeScript.Frontend.Tests/Toolchain.cs', 'Directory.Build.props']) assert.equal(classes([shared]), null, shared);
    const plan = {classes: classes([source]), programs: []};
    assert.ok(command('compiler.test[typescript]', new Map(), plan).argv.at(-1).includes('FullyQualifiedName~.TimerTests.'));
    assert.equal(command('compiler.test[typescript]').env.RILL_TEST_TIER, 'everyday');
    assert.equal(command('compiler.test[corpus]').env.RILL_TEST_TIER, 'weekly');
});

test('an edited corpus program runs alone', () => {
    const files = ['components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Exercism/say/say.ts', 'components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Exercism/README.md'];
    assert.deepEqual(programs(files), ['say']);
    const {argv, env} = command('compiler.test[corpus]', new Map(), {classes: [], programs: ['say']});
    assert.equal(argv.at(-1), '(DisplayName~say)&FullyQualifiedName~CorpusTests');
    assert.equal(env.RILL_TEST_TIER, 'all');
});

test('a component is compared with the commit pinned at the merge base, file by file', t => {
    const directory = mkdtempSync(join(tmpdir(), 'caldril-components-'));
    t.after(() => rmSync(directory, {recursive: true, force: true}));
    const git = (cwd, ...args) => execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgSign=false',
        '-c', 'protocol.file.allow=always', ...args], {cwd, stdio: ['ignore', 'pipe', 'pipe']});
    const [part, whole] = ['part', 'whole'].map(name => join(directory, name));
    for (const cwd of [part, whole]) {
        mkdirSync(cwd);
        git(cwd, 'init', '-q', '-b', 'main');
        writeFileSync(join(cwd, 'file'), 'one');
        git(cwd, 'add', '.');
        git(cwd, 'commit', '-qm', 'base');
    }
    git(whole, 'submodule', 'add', '-q', part, 'components/part');
    git(whole, 'commit', '-qm', 'pin');
    git(whole, 'switch', '-qc', 'topic');
    const inside = join(whole, 'components/part');
    assert.deepEqual(changedPaths({base: 'main'}, whole), []);
    writeFileSync(join(inside, 'committed'), '');
    git(inside, 'add', '.');
    git(inside, 'commit', '-qm', 'component work');
    writeFileSync(join(inside, 'file'), 'two');
    writeFileSync(join(inside, 'untracked'), '');
    const expected = ['committed', 'file', 'untracked'].map(name => 'components/part/' + name);
    assert.deepEqual(changedPaths({base: 'main'}, whole), expected);
    git(whole, 'add', '.');
    git(whole, 'commit', '-qm', 'new pin');
    assert.deepEqual(changedPaths({base: 'main'}, whole), expected);
    assert.deepEqual(changedPaths({merge: 'HEAD'}, whole), ['components/part/committed']);
});

test('mixed paths union checks and preserve each reason on prerequisites', () => {
    const files = ['components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/A.cs', 'examples/familytree.ts',
        'components/caldril-vm/tests/browser/A.test.mjs', 'spec/new.html'];
    fixture(files, [...ts, ...docs, ...browser, 'examples.test']);
    const reasons = select(['components/caldril-vm/tests/browser/a', 'components/caldril-vm/tests/browser/b']);
    assert.equal(reasons.get('package.build').size, 2);
});

test('unknown paths select the full gate even alongside a known path', () => {
    fixture(['unknown/brand-new', 'spec/README.html'], checks);
    assert.match([...select(['unknown/brand-new']).get('vm.build')][0], /fallback/);
    assert.deepEqual(sorted(select([], true).keys()), sorted(checks));
});

test('every tracked path has an explicit rule', () => {
    const files = execFileSync('git', ['ls-files', '-z'], {cwd: root, encoding: 'utf8'}).split('\0').filter(Boolean);
    assert.deepEqual(files.filter(path => !ruleFor(path)), []);
});

test('every dependency precedes its consumer and every external registry command exists', () => {
    const registry = JSON.parse(readFileSync(new URL('scripts/registry.json', root))).scripts.map(s => s.id);
    const builtins = new Set(['repo.validate-registry', 'verify.selector', 'vm.fuzz-seeds', 'native-wasm.parity',
        ...['compiler', 'backend', 'rename', 'guard', 'typescript', 'rmod', 'corpus', 'grammarcheck'].map(suite => `compiler.test[${suite}]`)]);
    const keys = [...checks, ...Object.keys(map.needs), ...Object.values(map.needs).flat(),
        ...Object.values(map.groups).flat(), ...[...map.rules, ...map.additionalRules].flatMap(rule => rule[1]),
        ...Object.keys(map.optionsWhenSelected), ...Object.values(map.optionsWhenSelected).flatMap(Object.keys)];
    for (const key of keys) {
        if (key.startsWith('@')) assert.ok(key === '@all' || Object.hasOwn(map.groups, key.slice(1)), key);
        else assert.ok(checks.includes(key) && (registry.includes(key) || builtins.has(key)), key);
    }
    assert.equal(new Set(checks).size, checks.length);
    for (const [stage, ids] of map.stages.entries()) {
        for (const id of ids) {
            const {argv} = command(id);
            if (argv[0] === 'rl' && argv[1] === 'run') assert.ok(registry.includes(argv[2]), argv[2]);
            for (const dep of map.needs[id] ?? []) {
                for (const key of dep.startsWith('@') ? map.groups[dep.slice(1)] : [dep])
                    assert.ok(map.stages.slice(0, stage).flat().includes(key), id + ' needs ' + key);
            }
        }
    }
});

test('a failed build blocks dependent tests and independent checks still complete', async t => {
    t.mock.method(console, 'log', () => {});
    t.mock.method(console, 'error', () => {});
    const ran = [];
    const selected = select(['components/caldril-vm/tests/browser/a', 'spec/new.html']);
    const ok = await execute(selected, async id => {
        ran.push(id);
        if (id === 'package.build') throw Error('fixture failure');
    });
    assert.equal(ok, false);
    assert.ok(ran.includes('ids.check'));
    assert.ok(!ran.includes('wasm.test'));
});

test('merge-base diff includes branch commits, staging, edits, untracked and both rename paths', t => {
    const cwd = mkdtempSync(join(tmpdir(), 'caldril-diff-'));
    t.after(() => rmSync(cwd, {recursive: true, force: true}));
    const git = (...args) => execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.com',
        '-c', 'commit.gpgSign=false', ...args], {cwd});
    const write = name => writeFileSync(join(cwd, name), name);
    git('init', '-q', '-b', 'main');
    for (const name of ['old', 'edit', 'delete']) write(name);
    git('add', '.');
    git('commit', '-qm', 'base');
    git('branch', 'topic');
    write('main only');
    git('add', '.');
    git('commit', '-qm', 'main advance');
    git('switch', '-q', 'topic');
    write('committed');
    git('add', '.');
    git('commit', '-qm', 'topic advance');
    renameSync(join(cwd, 'old'), join(cwd, 'new'));
    git('add', '-A');
    writeFileSync(join(cwd, 'edit'), 'changed');
    rmSync(join(cwd, 'delete'));
    write('untracked with spaces');
    assert.deepEqual(changedPaths({base: 'main'}, cwd), ['committed', 'delete', 'edit', 'new', 'old', 'untracked with spaces']);
    git('add', '-A');
    git('commit', '-qm', 'candidate');
    git('switch', '-q', 'main');
    git('merge', '-q', '--no-ff', '-m', 'merge', 'topic');
    write('after merge');
    assert.deepEqual(changedPaths({merge: 'HEAD'}, cwd), ['committed', 'delete', 'edit', 'new', 'old', 'untracked with spaces']);
});

test('parity inventory includes nested linked programs and excludes dependency images', async t => {
    const cwd = mkdtempSync(join(tmpdir(), 'caldril-inventory-'));
    t.after(() => rmSync(cwd, {recursive: true, force: true}));
    for (const dir of ['linked/case', 'flat.refs']) mkdirSync(join(cwd, dir), {recursive: true});
    for (const path of ['flat.rmod', 'flat.refs/Lib.rmod', 'linked/case/program.rmod', 'linked/case/Lib.rmod.lib'])
        writeFileSync(join(cwd, path), '');
    assert.deepEqual(await inventory(cwd), ['flat.rmod', 'linked/case/program.rmod'].map(path => join(cwd, path)));
});
