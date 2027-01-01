// Run from any directory. Git paths and child arguments never pass through a shell.
import { execFileSync, spawn } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';

export const root = new URL('../../', import.meta.url);
export const map = JSON.parse(readFileSync(new URL('../verify-impact.json', import.meta.url)));
export const checks = map.stages.flat();
const git = (cwd, ...args) => execFileSync('git', args, { cwd, encoding: 'utf8', maxBuffer: 64 << 20 });
const paths = result => result.split('\0').filter(Boolean);

// The component submodules: a path to the commit it is pinned to at a commit of caldril-system.
const pins = (cwd, ref) => new Map(paths(git(cwd, 'ls-tree', '-z', ref, 'components/')).map(line => /^160000 commit (\w+)\t(.+)$/s.exec(line))
    .filter(Boolean).map(([, commit, path]) => [path, commit]));

// Files changed since the merge base with a ref, or by a merge. A component's changes are its own files, from the commit
// that caldril-system pinned at that base to the component's working tree, whether or not the new pin is committed.
export function changedPaths({base, merge}, cwd = root) {
    const ref = git(cwd, 'rev-parse', '--verify', '--end-of-options', (base ?? merge) + '^{commit}').trim();
    const endpoints = merge ? [ref + '^1', ref] : [git(cwd, 'merge-base', 'HEAD', ref).trim()];
    const before = pins(cwd, endpoints[0]);
    const after = merge ? pins(cwd, ref) : before;
    const changed = paths(git(cwd, 'diff', '--name-only', '-z', '--no-renames', '--ignore-submodules=all', ...endpoints, '--'));
    if (!merge) changed.push(...paths(git(cwd, 'ls-files', '--others', '--exclude-standard', '-z')));
    for (const [path, commit] of before) {
        const component = join(typeof cwd === 'string' ? cwd : fileURLToPath(cwd), path);
        if (!existsSync(join(component, '.git'))) continue;
        if (merge && after.get(path) === commit) continue;
        const inside = paths(git(component, 'diff', '--name-only', '-z', '--no-renames', commit, ...(merge ? [after.get(path)] : []), '--'));
        if (!merge) inside.push(...paths(git(component, 'ls-files', '--others', '--exclude-standard', '-z')));
        changed.push(...inside.map(file => path + '/' + file));
    }
    return [...new Set(changed)].sort();
}

function matches(path, patterns) {
    return patterns.some(pattern => pattern.endsWith('/**') && !pattern.slice(0, -3).includes('*')
        ? path.startsWith(pattern.slice(0, -2)) : posix.matchesGlob(path, pattern));
}

export function ruleFor(path) {
    return map.rules.find(([patterns]) => matches(path, patterns));
}

function expand(key) {
    const members = key === '@all' ? checks : key.startsWith('@') ? map.groups[key.slice(1)].flatMap(expand) : [key];
    for (const member of members) if (!checks.includes(member)) throw Error('Unknown impact check ' + member);
    return members;
}

// The checks a file's rules name, without what those checks need.
function named(file) {
    const rule = ruleFor(file);
    return [...new Set([...(rule?.[1] ?? ['@all']), ...map.additionalRules.filter(([patterns]) => matches(file, patterns)).flatMap(([, keys]) => keys)]
        .flatMap(expand))];
}

// Every check a change reaches with its reasons, or all of them. With `everyday`, the checks of the weekly tier are left
// out and named in `later`, except that a file which only weekly checks cover keeps them: nothing else would test it.
export function select(files, all = false, everyday = false) {
    const selected = new Map();
    const later = new Set();
    function add(key, reason) {
        if (!selected.has(key)) selected.set(key, new Set());
        if (selected.get(key).has(reason)) return;
        selected.get(key).add(reason);
        for (const need of map.needs[key] ?? []) for (const member of expand(need)) add(member, reason);
    }
    if (all) for (const key of checks) add(key, '--all');
    for (const file of files) {
        const reason = JSON.stringify(file) + (ruleFor(file) ? '' : ' (fallback)');
        const keys = named(file);
        const isTest = key => /[.]test|parity|fuzz/.test(key);
        const daily = keys.filter(key => !map.weekly.includes(key));
        const narrowed = everyday && daily.some(isTest);
        for (const key of narrowed ? daily : keys) add(key, reason);
        if (narrowed) for (const key of keys) if (map.weekly.includes(key)) later.add(key);
    }
    for (const key of selected.keys()) later.delete(key);
    return Object.assign(selected, {later});
}

const compiler = 'components/caldril-compiler/';
const projects = {
    compiler: 'Caldril.Compiler.Tests', backend: 'Caldril.Backend.Tests', rmod: 'Caldril.Rmod.FragmentTests',
    guard: 'Caldril.ModuleGuard.Tests', typescript: 'Caldril.TypeScript.Frontend.Tests',
    corpus: 'Caldril.TypeScript.Frontend.Tests', grammarcheck: 'Caldril.TypeScriptGrammarCheck.Tests'
};
const suiteOf = id => /^compiler\.test\[(\w+)\]$/.exec(id)?.[1];

// The commits that say which tests go with which sources: a source's tests are those that changed with it.
function history() {
    const log = git(new URL(compiler, root), 'log', '-n', '1500', '--no-merges', '--format=%x00', '--name-only', '--', 'src', 'tests');
    // A sweeping commit pairs everything with everything.
    return log.split('\0').map(commit => commit.split('\n').filter(Boolean)).filter(files => files.length > 0 && files.length <= 80);
}

// The test classes to run for a change in the two large projects: those it edits, those that changed most often with the
// sources it edits, and a few whole programs. Null means the whole everyday tier: the change is to something every test uses.
const mostTogether = 30;
export function testClasses(files, commits = history(), exists = path => existsSync(new URL(compiler + path, root))) {
    const className = path => posix.basename(path).split('.')[0];
    const classes = new Set(map.core);
    const together = new Map();
    for (const file of files) {
        if (!file.startsWith(compiler)) continue;
        const inside = file.slice(compiler.length);
        if (/^tests\/.*Tests(\.\w+)*\.cs$/.test(inside)) classes.add(className(inside));
        else if (/^tests\/[^/]*$|^tests\/.*\.cs(proj)?$|\.props$|\.targets$|^global\.json$/.test(inside)) return null;
        else if (inside.startsWith('src/')) {
            for (const commit of commits) {
                if (!commit.includes(inside)) continue;
                for (const path of commit) {
                    if (/^tests\/.*Tests(\.\w+)*\.cs$/.test(path) && exists(path)) together.set(className(path), (together.get(className(path)) ?? 0) + 1);
                }
            }
        }
    }
    for (const [name] of [...together].sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)).slice(0, mostTogether)) classes.add(name);
    return [...classes].sort();
}

// The corpus programs a change edits.
export function programs(files) {
    const directories = map.corpora.map(name => compiler + 'tests/Caldril.TypeScript.Frontend.Tests/' + name + '/');
    return [...new Set(files.flatMap(file => directories.filter(directory => file.startsWith(directory))
        .map(directory => file.slice(directory.length).split('/')).filter(parts => parts.length > 1).map(parts => parts[0])))].sort();
}

// plan is null for the whole of a check (--all), otherwise {classes, programs} for the everyday selection.
export function command(id, selected = new Map(), plan = null) {
    const suite = suiteOf(id);
    if (suite) {
        const edited = plan?.programs ?? [];
        const filter = suite === 'corpus' && edited.length ? '(' + edited.map(name => 'DisplayName~' + name).join('|') + ')&FullyQualifiedName~CorpusTests'
            : plan?.classes && ['typescript', 'compiler'].includes(suite) ? plan.classes.map(name => `FullyQualifiedName~.${name}.`).join('|') : null;
        const tier = suite !== 'corpus' ? 'everyday' : edited.length ? 'all' : 'weekly';
        return {cwd: new URL(compiler, root), env: {RILL_TEST_TIER: tier}, argv: ['dotnet', 'test', 'tests/' + projects[suite], '--no-build',
            ...(filter ? ['--filter', filter] : [])]};
    }
    const commands = {
        'repo.validate-registry': ['rl', 'validate'],
        'verify.selector': [process.execPath, '--test', 'scripts/verify/affected.test.mjs', 'scripts/verify/weekly.test.mjs', 'scripts/verify/dev-build.test.mjs'],
        'vm.fuzz-seeds': [process.execPath, 'scripts/verify/fuzz-seeds.mjs'],
        'native-wasm.parity': [process.execPath, 'scripts/verify/parity.mjs'],
        // Only the test projects that run, not the whole solution.
        ...(plan ? {'compiler.build': ['dotnet', 'build', '.scratch/verify/affected.slnf', '--configuration', 'Debug', '--nologo', '-v', 'q']} : {})
    };
    const args = {
        'ids.check': ['--final'], 'vm.test': ['--no-build'],
        'rdpg.test': ['--no-build'], 'shapes.test': ['--no-build'], 'hosting.test': ['--no-build'], 'compiler.fuzz': ['--iterations', '1']
    };
    const options = Object.entries(map.optionsWhenSelected[id] ?? {})
        .flatMap(([trigger, flags]) => selected.has(trigger) ? flags : []);
    return {cwd: root, argv: commands[id] ?? ['rl', 'run', id, ...(args[id] ?? []), ...options]};
}

function writeSolutionFilter(selected) {
    const directory = new URL('.scratch/verify/', root);
    mkdirSync(directory, {recursive: true});
    const names = [...new Set([...selected.keys()].map(suiteOf).filter(Boolean).map(suite => projects[suite]))];
    writeFileSync(new URL('affected.slnf', directory), JSON.stringify({solution: {path: '../../components/caldril-compiler/Caldril.Compiler.slnx',
        projects: names.map(name => `tests/${name}/${name}.csproj`)}}, null, 2) + '\n');
}

async function run(id, env, selected, plan) {
    const spawnAll = async (cwd, argv, extra) => {
        console.log('RUN', id, ...argv);
        const code = await new Promise((resolve, reject) => {
            const child = spawn(argv[0], argv.slice(1), {cwd, env: {...env, ...extra}, stdio: 'inherit',
                shell: process.platform === 'win32' && argv[0] === 'npm'});
            child.on('error', reject);
            child.on('exit', code => resolve(code ?? 1));
        });
        if (code !== 0) throw Error('exit ' + code);
    };
    const {cwd, argv, env: extra} = command(id, selected, plan);
    // The compiler's tests run the VM's Release tools; its Debug build is for the VM's own tests.
    if (id === 'vm.build') await spawnAll(root, ['rl', 'run', 'vm.build', '--', '--config', 'release', '--tools']);
    if (id !== 'vm.build' || !plan || selected.has('vm.test')) await spawnAll(cwd, argv, extra);
}

// Stage barriers protect shared build directories. On failure, still run unrelated checks.
// One build or test suite at a time: each already uses the cores it may (TestGate.cs), and others need the rest.
export async function execute(selected, action) {
    const failed = new Set();
    let turn = Promise.resolve();
    const inTurn = (id, work) => /[.](test|build)|parity|fuzz/.test(id) ? turn = turn.catch(() => {}).then(work) : work();
    for (const stage of map.stages) {
        await Promise.all(stage.filter(id => selected.has(id)).map(async id => {
            const needs = selectDependencies(id);
            if (needs.some(need => failed.has(need))) {
                console.error('BLOCKED', id, 'by', needs.filter(n => failed.has(n)).join(', '));
                failed.add(id);
                return;
            }
            try {
                await inTurn(id, () => action(id));
                console.log('PASS', id);
            } catch (error) {
                console.error('FAIL', id, error.message);
                failed.add(id);
            }
        }));
    }
    return failed.size === 0;
}

function selectDependencies(id) {
    return (map.needs[id] ?? []).flatMap(key => key.startsWith('@') ? map.groups[key.slice(1)] : key);
}

if (import.meta.main) {
    const {values} = parseArgs({options: {
        base: {type: 'string'}, all: {type: 'boolean'}, everyday: {type: 'boolean'}, list: {type: 'boolean'}, merge: {type: 'string'}
    }});
    if ([values.base, values.all, values.merge].filter(Boolean).length > 1)
        throw Error('Supply at most one of --base <ref>, --all and --merge <ref>.');
    if (!values.all && !values.merge) values.base ??= 'origin/main';
    const files = values.all ? [] : changedPaths(values);
    const selected = select(files, values.all, !values.all);
    // The SDK's WebAssembly half is packaged on Linux only (scripts/sdk/test.sh).
    if (process.platform !== 'linux' && selected.delete('sdk.test')) console.log('SKIP sdk.test: Linux only.');
    const plan = values.all ? null : {classes: values.everyday ? null : testClasses(files), programs: programs(files)};
    for (const [id, reasons] of [...selected].sort((a, b) => checks.indexOf(a[0]) - checks.indexOf(b[0]))) {
        const shown = [...reasons];
        console.log('SELECT', id, shown.slice(0, 3).join(', ') + (shown.length > 3 ? ` and ${shown.length - 3} more` : ''));
    }
    if (values.all) console.log('TIER everyday and weekly: every check.');
    else {
        console.log(`TIER everyday: ${files.length} files changed since ${values.base ?? values.merge}.`);
        if (selected.has('compiler.test[typescript]') || selected.has('compiler.test[compiler]'))
            console.log(plan.classes ? `CLASSES ${plan.classes.join(' ')}` : 'CLASSES all of the everyday tier');
        if (selected.later.size) console.log(`LATER ${[...selected.later].join(', ')}: rl run verify.weekly covers these.`);
    }
    if (!values.list && !values.merge) {
        const started = performance.now();
        const env = {...process.env};
        delete env.RILL_TS_PROGRAMS_RECORD;
        delete env.RL_REGISTRY;
        const parity = selected.has('native-wasm.parity');
        const keep = parity && mkdtempSync(join(tmpdir(), 'caldril-parity-'));
        try {
            // The suites whose programs the parity check runs again keep them; a kept run is never skipped as passed.
            const kept = parity ? {RILL_TS_KEEP_DIR: keep} : {};
            const envFor = id => id === 'native-wasm.parity' || selectDependencies('native-wasm.parity').includes(id) ? {...env, ...kept} : env;
            if (plan && selected.has('compiler.build')) writeSolutionFilter(selected);
            if (!await execute(selected, id => run(id, envFor(id), selected, plan))) process.exitCode = 1;
        } finally {
            if (keep) rmSync(keep, {recursive: true, force: true});
        }
        console.log(process.exitCode ? 'FAILED' : 'PASSED', `in ${((performance.now() - started) / 1000).toFixed(0)} s`);
    }
}
