// The development build's stamps (scripts/dev/stamp.mjs, steps.json) and layout detection: a changed input
// must never be skipped, so every mechanism that decides a skip is tested here, on fixtures and against the
// repository's own project references.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join, relative, resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {check, loadSteps, measure, sync, write} from '../dev/stamp.mjs';
import {layoutOf} from '../dev/layout.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
const stepsFile = join(root, 'scripts/dev/steps.json');

// A scratch repository: Git tracks what is written with add(), so the walk of its files is Git's.
function fixture(files = {}) {
    const directory = mkdtempSync(join(tmpdir(), 'dev-stamp-'));
    execFileSync('git', ['init', '-q'], {cwd: directory});
    writeFileSync(join(directory, '.gitignore'), 'out/\n');
    const add = (name, text) => {
        mkdirSync(dirname(join(directory, name)), {recursive: true});
        writeFileSync(join(directory, name), text);
    };
    for (const [name, text] of Object.entries(files)) add(name, text);
    return {directory, add, remove: () => rmSync(directory, {recursive: true, force: true})};
}

const steps = (overrides = {}) => ({
    version: 1,
    stampDirectory: '.scratch/stamps',
    steps: {
        build: {
            inputs: ['src', 'tool.config', 'scripts/step.sh'],
            tokens: ['=Debug', ['node', '-p', '"v1"']],
            outputs: ['bin/out.txt', 'bin/tree'],
            ...overrides,
        },
        after: {needs: ['build'], inputs: ['docs'], outputs: ['bin/after.txt']},
    },
});

const sources = {'src/a.txt': 'a', 'src/deep/b.txt': 'b', 'tool.config': 'c', 'scripts/step.sh': 'echo', 'docs/d.md': 'd'};
const produce = directory => {
    mkdirSync(join(directory, 'bin/tree'), {recursive: true});
    writeFileSync(join(directory, 'bin/out.txt'), 'out');
    writeFileSync(join(directory, 'bin/tree/x'), 'x');
    writeFileSync(join(directory, 'bin/after.txt'), 'after');
};

test('a step is fresh after its stamp is written and stale before', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        assert.equal(check(repo.directory, steps(), 'build').fresh, false);
        assert.match(check(repo.directory, steps(), 'build').reason, /no stamp/);
        write(repo.directory, steps(), 'build');
        assert.equal(check(repo.directory, steps(), 'build').fresh, true);
        assert.equal(check(repo.directory, steps(), 'build', {force: true}).fresh, false, '--force never skips');
    } finally { repo.remove(); }
});

test('changing any one listed input makes the step stale, and names the file', () => {
    for (const changed of ['src/a.txt', 'src/deep/b.txt', 'tool.config', 'scripts/step.sh']) {
        const repo = fixture(sources);
        try {
            produce(repo.directory);
            write(repo.directory, steps(), 'build');
            appendFileSync(join(repo.directory, changed), 'x');
            const result = check(repo.directory, steps(), 'build');
            assert.equal(result.fresh, false, changed);
            assert.match(result.reason, new RegExp('inputs changed.*' + changed.replace('.', '\\.')));
        } finally { repo.remove(); }
    }
});

test('a file added to or removed from an input directory makes the step stale', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        write(repo.directory, steps(), 'build');
        repo.add('src/new.txt', 'new');
        assert.equal(check(repo.directory, steps(), 'build').fresh, false, 'an untracked file that Git does not ignore counts');
        rmSync(join(repo.directory, 'src/new.txt'));
        assert.equal(check(repo.directory, steps(), 'build').fresh, true);
        execFileSync('git', ['add', '-A'], {cwd: repo.directory});
        write(repo.directory, steps(), 'build');
        rmSync(join(repo.directory, 'src/a.txt'));
        const result = check(repo.directory, steps(), 'build');
        assert.equal(result.fresh, false);
        assert.match(result.reason, /src\/a\.txt/);
    } finally { repo.remove(); }
});

test('files Git ignores, and a changed time with the same content, never count', () => {
    const repo = fixture({...sources, 'src/out/ignored.txt': 'i'});
    try {
        produce(repo.directory);
        write(repo.directory, steps(), 'build');
        // src/out/ matches the ignore rule `out/`.
        appendFileSync(join(repo.directory, 'src/out/ignored.txt'), 'changed');
        const later = new Date(Date.now() + 60_000);
        execFileSync('touch', ['-d', later.toISOString(), join(repo.directory, 'src/a.txt')]);
        assert.equal(check(repo.directory, steps(), 'build').fresh, true);
    } finally { repo.remove(); }
});

test('a changed tool version, a changed output and a missing output each make the step stale', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        write(repo.directory, steps(), 'build');
        assert.equal(check(repo.directory, steps({tokens: ['=Release', ['node', '-p', '"v1"']]}), 'build').fresh, false, 'a literal token');
        assert.match(check(repo.directory, steps({tokens: ['=Debug', ['node', '-p', '"v2"']]}), 'build').reason, /inputs changed/, 'a command token');
        assert.match(check(repo.directory, steps({tokens: ['=Debug', ['no-such-tool-xyz', '--version']]}), 'build').reason, /inputs changed/, 'a tool that is gone');

        appendFileSync(join(repo.directory, 'bin/tree/x'), 'tamper');
        const tampered = check(repo.directory, steps(), 'build');
        assert.equal(tampered.fresh, false);
        assert.match(tampered.reason, /outputs changed.*bin\/tree\/x/);
        writeFileSync(join(repo.directory, 'bin/tree/x'), 'x');
        assert.equal(check(repo.directory, steps(), 'build').fresh, true);

        rmSync(join(repo.directory, 'bin/out.txt'));
        assert.match(check(repo.directory, steps(), 'build').reason, /outputs changed.*bin\/out\.txt/);
    } finally { repo.remove(); }
});

test('a step that needs another is stale when the other one was rebuilt on new inputs', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        write(repo.directory, steps(), 'build');
        write(repo.directory, steps(), 'after');
        assert.equal(check(repo.directory, steps(), 'after').fresh, true);
        appendFileSync(join(repo.directory, 'src/a.txt'), 'x');
        write(repo.directory, steps(), 'build');
        assert.equal(check(repo.directory, steps(), 'after').fresh, false);
    } finally { repo.remove(); }
});

test('a step that needs another one\'s outputs reruns only when those bytes change', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        const definition = steps();
        definition.steps.after = {needsOutputs: ['build'], inputs: ['docs'], outputs: ['bin/after.txt']};
        write(repo.directory, definition, 'build');
        write(repo.directory, definition, 'after');
        appendFileSync(join(repo.directory, 'src/a.txt'), 'x');
        write(repo.directory, definition, 'build');
        assert.equal(check(repo.directory, definition, 'after').fresh, true, 'the inputs of build changed, its outputs did not');
        writeFileSync(join(repo.directory, 'bin/out.txt'), 'new bytes');
        write(repo.directory, definition, 'build');
        assert.equal(check(repo.directory, definition, 'after').fresh, false, 'its outputs changed');
    } finally { repo.remove(); }
});

test('a missing input is an error, never a skip', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        assert.throws(() => measure(repo.directory, steps({inputs: ['src', 'no/such/input']}), 'build'), /no\/such\/input does not exist/);
    } finally { repo.remove(); }
});

test('a link in outputs counts by its target and its target is content', () => {
    const repo = fixture(sources);
    try {
        produce(repo.directory);
        writeFileSync(join(repo.directory, 'real.bin'), '1');
        symlinkSync(join(repo.directory, 'real.bin'), join(repo.directory, 'bin/link'));
        const withLink = steps({outputs: ['bin/link']});
        write(repo.directory, withLink, 'build');
        assert.equal(check(repo.directory, withLink, 'build').fresh, true);
        writeFileSync(join(repo.directory, 'real.bin'), '2');
        assert.equal(check(repo.directory, withLink, 'build').fresh, false);
    } finally { repo.remove(); }
});

test('sync copies what changed, removes what an earlier sync wrote and this one does not, and leaves the rest', () => {
    const repo = fixture({'from/a': 'a', 'from/sub/b': 'b', 'to/keep': 'keep'});
    try {
        const manifest = '.scratch/m.manifest';
        let result = sync(repo.directory, ['from'], 'to', manifest);
        assert.deepEqual(result, {files: 2, copied: 2, removed: 0});
        assert.equal(readFileSync(join(repo.directory, 'to/sub/b'), 'utf8'), 'b');
        result = sync(repo.directory, ['from'], 'to', manifest);
        assert.deepEqual(result, {files: 2, copied: 0, removed: 0});
        rmSync(join(repo.directory, 'from/sub'), {recursive: true});
        writeFileSync(join(repo.directory, 'from/a'), 'a2');
        result = sync(repo.directory, ['from'], 'to', manifest);
        assert.deepEqual(result, {files: 1, copied: 1, removed: 1});
        assert.equal(existsSync(join(repo.directory, 'to/sub/b')), false);
        assert.equal(readFileSync(join(repo.directory, 'to/keep'), 'utf8'), 'keep', 'a file no sync wrote stays');
    } finally { repo.remove(); }
});

test('layout detection names the dev layout, the packaged one or none, and a stale dev layout', () => {
    const repo = fixture(sources);
    try {
        mkdirSync(join(repo.directory, 'scripts/dev'), {recursive: true});
        const definition = {version: 1, stampDirectory: '.scratch/stamps', steps: {build: steps().steps.build}};
        writeFileSync(join(repo.directory, 'scripts/dev/steps.json'), JSON.stringify(definition));
        assert.equal(layoutOf(repo.directory).kind, 'none');
        mkdirSync(join(repo.directory, 'bin'), {recursive: true});
        writeFileSync(join(repo.directory, 'bin/caldril-compile'), '');
        assert.equal(layoutOf(repo.directory).kind, 'packaged');
        produce(repo.directory);
        mkdirSync(join(repo.directory, 'bin/.dev'), {recursive: true});
        writeFileSync(join(repo.directory, 'bin/.dev/layout'), 'dev\n');
        assert.equal(layoutOf(repo.directory).kind, 'dev');
        assert.equal(layoutOf(repo.directory).stale.length, 1, 'no stamp yet');
        write(repo.directory, definition, 'build');
        assert.deepEqual(layoutOf(repo.directory).stale, []);
        appendFileSync(join(repo.directory, 'src/a.txt'), 'x');
        assert.match(layoutOf(repo.directory).stale[0], /^build \(inputs changed/);
    } finally { repo.remove(); }
});

// --- The repository's own step lists.

const real = loadSteps(stepsFile);
const underInputs = (step, path) => step.inputs.some(input => path === input || path.startsWith(input + '/'));

test('every input of every step exists, and every step has a function in build.sh', () => {
    const script = readFileSync(join(root, 'scripts/dev/build.sh'), 'utf8');
    for (const [name, step] of Object.entries(real.steps)) {
        assert.ok(step.inputs.length, name + ' lists inputs');
        for (const input of step.inputs) assert.ok(existsSync(join(root, input)), `${name}: input ${input} exists`);
        assert.match(script, new RegExp(`^step_${name.replaceAll('-', '_')}\\(\\) \\{`, 'm'), `build.sh runs ${name}`);
        assert.ok(step.inputs.includes('scripts/dev/build.sh'), `${name} rebuilds when build.sh changes`);
        for (const needed of [...step.needs ?? [], ...step.needsOutputs ?? []]) assert.ok(real.steps[needed], `${name} needs ${needed}`);
    }
});

test('the compiler step builds every project scripts/verify/fast.json runs', () => {
    const fast = JSON.parse(readFileSync(join(root, 'scripts/verify/fast.json'), 'utf8'));
    const projects = new Set(real.steps.compiler.projects);
    for (const project of new Set(fast.filter(group => group.project).map(group => group.project)))
        assert.ok(projects.has(`components/caldril-compiler/tests/${project}/${project}.csproj`), `${project} is built by dev.build`);
    assert.ok(projects.has('components/caldril-compiler/src/csharp/tools/caldril-compile/caldril-compile.csproj') && projects.has('components/caldril-compiler/src/csharp/tools/caldril-index/caldril-index.csproj'));
    for (const project of projects) {
        if (project.includes('/tests/')) assert.ok(real.steps.compiler.outputs.includes(`${dirname(project)}/bin/Debug`), `${project}'s output is hashed`);
    }
});

// Every file a project of the compiler step names by a relative path lies under an input of the step. This is
// how a reference that leaves compiler/ (to rdpg, std/, ...) is found missing from the list. $(RdpgRoot), set in
// components/caldril-compiler/Directory.Build.props, stands for rdpg's directory.
test('the compiler step lists every file its projects reach outside their own directories', () => {
    const step = real.steps.compiler;
    const seen = new Set();
    const props = readFileSync(join(root, 'components/caldril-compiler/Directory.Build.props'), 'utf8');
    const rdpgRoot = resolve(root, 'components/caldril-compiler', props.match(/<RdpgRoot[^>]*>.*?\$\(MSBuildThisFileDirectory\)([^'<]+)/)[1].replaceAll('\\', '/'));
    const visit = project => {
        if (seen.has(project)) return;
        seen.add(project);
        const base = dirname(project);
        const text = readFileSync(join(root, project), 'utf8').replace(/<!--[\s\S]*?-->/g, '')
            .replaceAll('$(RdpgRoot)', relative(resolve(root, base), rdpgRoot) || '.');
        const references = [...text.matchAll(/(?:Include|Update|Import\s+Project|Project)="([^"$]+)"/g)].map(match => match[1]).filter(value => value.includes('..'));
        const properties = [...text.matchAll(/<RdpgRoot[^>]*>\$\(MSBuildThisFileDirectory\)([^<]+)</g)].map(match => match[1]);
        for (const reference of [...references, ...properties]) {
            for (const part of reference.split(';')) {
                const path = relative(root, resolve(root, base, part.replaceAll('\\', '/').replace(/\*.*$/, '')));
                assert.ok(underInputs(step, path.replace(/\/$/, '')), `${project} reaches ${path}, which compiler's inputs do not list`);
                if (part.endsWith('.csproj') || part.endsWith('.csproj"')) visit(path);
            }
        }
    };
    for (const project of step.projects) visit(project);
    assert.ok(seen.size > 8, 'the walk followed project references');
    // The project files themselves, and rdpg, which caldril-compile compiles.
    assert.ok([...seen].some(project => project.startsWith('components/caldril-rdpg/')), 'rdpg is reached through Caldril.TypeScript.Frontend');
});

test('the VM\'s CMake files name nothing outside components/caldril-vm/', () => {
    const vm = join(root, 'components/caldril-vm');
    const sources = readdirSync(vm, {recursive: true})
        .filter(file => /CMakeLists\.txt$|\.cmake$/.test(file) && !file.startsWith('out'));
    assert.ok(sources.includes('CMakeLists.txt'));
    for (const source of sources) {
        const body = readFileSync(join(vm, source), 'utf8');
        for (const match of body.matchAll(/(?:\$\{CMAKE_CURRENT_SOURCE_DIR\}\/|\$\{PROJECT_SOURCE_DIR\}\/|\$\{CMAKE_SOURCE_DIR\}\/|\s)(\.\.\/[\w./-]+)/g))
            assert.ok(!relative(vm, resolve(vm, dirname(source), match[1])).startsWith('..'), `${source} reaches ${match[1]}`);
    }
});

test('the browser VM step copies eng/build-wasm.sh\'s Emscripten discovery and environment verbatim', () => {
    const lines = text => text.split('\n').map(line => line.trim()).filter(Boolean);
    const copies = readFileSync(join(root, 'scripts/dev/emscripten.sh'), 'utf8').split('# --- begin copy of eng/build-wasm.sh\n').slice(1)
        .map(part => lines(part.split('  # --- end copy')[0]));
    assert.equal(copies.length, 2);
    const ci = lines(readFileSync(join(root, 'eng/build-wasm.sh'), 'utf8'));
    for (const copy of copies) {
        const at = ci.indexOf(copy[0]);
        assert.ok(at >= 0, 'the copy starts at a line of eng/build-wasm.sh: ' + copy[0]);
        assert.deepEqual(ci.slice(at, at + copy.length), copy);
    }
});

test('the CI path sets ContinuousIntegrationBuild, and every .NET area of the repository maps its paths under it', () => {
    for (const script of ['eng/build-linux.sh', 'eng/build-wasm.sh'])
        assert.match(readFileSync(join(root, script), 'utf8'), /^export ContinuousIntegrationBuild=true$/m, script);
    for (const script of ['eng/build-windows.ps1', 'eng/build-wasm.ps1'])
        assert.match(readFileSync(join(root, script), 'utf8'), /\$env:ContinuousIntegrationBuild = "true"/, script);
    for (const area of ['components/caldril-compiler', 'components/caldril-rdpg', 'components/caldril-vm/hosting/dotnet'])
        assert.match(readFileSync(join(root, area, 'Directory.Build.props'), 'utf8'), /Import Project="\$\(MSBuildThisFileDirectory\)(\.\.\/)*eng\/ReproducibleBuild\.props"/, area);
    assert.match(readFileSync(join(root, 'scripts/dev/build.sh'), 'utf8'), /env ContinuousIntegrationBuild=true dotnet publish/);
});
