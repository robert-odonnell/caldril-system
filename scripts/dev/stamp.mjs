// Stamps for the development build (rl run dev.build): a step records a hash of its inputs and of its
// outputs, and is skipped when both still match.
//
//   node scripts/dev/stamp.mjs check <step> [--force] [--root <dir>] [--steps <file>]
//   node scripts/dev/stamp.mjs write <step> [--root <dir>] [--steps <file>]
//   node scripts/dev/stamp.mjs hash <step> [--root <dir>] [--steps <file>]
//   node scripts/dev/stamp.mjs list [--root <dir>] [--steps <file>]
//   node scripts/dev/stamp.mjs sync --from <dir> [--from <dir>...] --to <dir> --manifest <file> [--root <dir>]
//
// scripts/dev/steps.json lists every step's inputs, tool-version commands, outputs and the steps it
// needs. Nothing is inferred: an input that is not listed there is not hashed, so a change to it does
// not rebuild. scripts/dev/stamp.test.mjs checks the lists against the projects' own references.
//
// The inputs of a directory are the files Git tracks there plus the files it does not ignore, so
// build output and scratch files never count and no list of excluded names can go stale. Outside a Git
// work tree the directory's files are walked and the names bin, obj, out and .scratch are skipped.
// A file's hash is its content's SHA-256, never its time. check exits 0 when the step is up to date
// and 1 when it must run; the reason is printed either way.
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, readlinkSync, renameSync, rmSync, statSync, writeFileSync} from 'node:fs';
import {dirname, join, relative, resolve, sep} from 'node:path';
import {fileURLToPath} from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const defaultRoot = resolve(here, '..', '..');
const skippedNames = new Set(['bin', 'obj', 'out', '.scratch', '.git', 'node_modules']);

const sha256 = data => createHash('sha256').update(data).digest('hex');
const fail = message => { console.error('error: ' + message); process.exit(2); };

export function loadSteps(file) {
    const steps = JSON.parse(readFileSync(file, 'utf8'));
    if (steps.version !== 1) throw Error(`${file}: unsupported version ${steps.version}`);
    return steps;
}

// The files under a path, as paths relative to the root, in byte order.
function filesUnder(root, path) {
    const absolute = join(root, path);
    if (!lstatSync(absolute).isDirectory()) return [path.split(sep).join('/')];
    try {
        // A submodule is its own repository: the superproject lists it as one entry (its gitlink),
        // so its files are listed by git inside it.
        const inner = existsSync(join(absolute, '.git'));
        const listed = execFileSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard', ...(inner ? [] : ['--', path])],
            {cwd: inner ? absolute : root, encoding: 'utf8', maxBuffer: 256 << 20, stdio: ['ignore', 'pipe', 'ignore']});
        const prefix = inner ? path.split(sep).join('/') + '/' : '';
        const files = [];
        for (const entry of new Set(listed.split('\0').filter(Boolean))) {
            const relative = prefix + entry;
            const full = join(root, relative);
            if (lstatSyncSafe(full)?.isDirectory()) files.push(...filesUnder(root, relative));
            else files.push(relative);
        }
        return files.sort();
    } catch {
        const found = [];
        const walk = directory => {
            for (const entry of readdirSync(join(root, directory), {withFileTypes: true})) {
                if (skippedNames.has(entry.name)) continue;
                const child = directory + '/' + entry.name;
                if (entry.isDirectory()) walk(child); else found.push(child);
            }
        };
        walk(path.split(sep).join('/'));
        return found.sort();
    }
}

function lstatSyncSafe(path) {
    try { return lstatSync(path); } catch { return null; }
}

// One file's entry in a hash: its content, or what a missing or linked file is.
function fileDigest(root, path) {
    const absolute = join(root, path);
    const stat = lstatSyncSafe(absolute);
    if (!stat) return 'missing';
    if (stat.isSymbolicLink()) {
        const target = readlinkSync(absolute);
        const resolved = lstatSyncSafe(absolute) && existsSync(absolute) && statSync(absolute).isFile() ? sha256(readFileSync(absolute)) : 'dangling';
        return `link:${target}:${resolved}`;
    }
    return sha256(readFileSync(absolute));
}

// path -> digest for each listed path, directories expanded.
export function digests(root, paths, {outputs = false} = {}) {
    const map = new Map();
    for (const path of paths) {
        const absolute = join(root, path);
        const stat = lstatSyncSafe(absolute);
        if (!stat) {
            if (outputs) { map.set(path, 'missing'); continue; }
            throw Error(`input ${path} does not exist`);
        }
        if (stat.isDirectory()) {
            const files = outputs ? walkAll(root, path) : filesUnder(root, path);
            for (const file of files) map.set(file, fileDigest(root, file));
        } else {
            map.set(path, fileDigest(root, path));
            // An output named *.manifest stands for the files it lists (sync writes it).
            if (outputs && path.endsWith('.manifest'))
                for (const listed of readFileSync(absolute, 'utf8').split('\n').filter(Boolean)) map.set(listed, fileDigest(root, listed));
        }
    }
    return map;
}

function walkAll(root, path) {
    const found = [];
    const walk = directory => {
        for (const entry of readdirSync(join(root, directory), {withFileTypes: true})) {
            const child = directory + '/' + entry.name;
            if (entry.isDirectory()) walk(child); else found.push(child);
        }
    };
    walk(path.split(sep).join('/'));
    return found.sort();
}

export const combine = (map, extra = []) => {
    const hash = createHash('sha256');
    for (const line of extra) hash.update(line + '\n');
    for (const path of [...map.keys()].sort()) hash.update(path + '\0' + map.get(path) + '\n');
    return hash.digest('hex');
};

// The tool versions of a step: a string is a literal (a build configuration, say); an array is a command whose
// first output line counts. A command that cannot run counts as its own value: a missing tool is a different
// toolchain, so it changes the hash.
function tokensOf(step) {
    return (step.tokens ?? []).map(entry => {
        if (typeof entry === 'string') return {command: entry, value: entry};
        try {
            const out = execFileSync(entry[0], entry.slice(1), {encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], timeout: 30000});
            return {command: entry.join(' '), value: out.trim().split('\n')[0]};
        } catch (error) {
            return {command: entry.join(' '), value: 'unavailable:' + (error.code ?? error.status ?? 'error')};
        }
    });
}

export function stampPath(root, steps, name) {
    return join(root, steps.stampDirectory, name + '.json');
}

function readStamp(root, steps, name) {
    try { return JSON.parse(readFileSync(stampPath(root, steps, name), 'utf8')); } catch { return null; }
}

// The current inputs and outputs of a step.
export function measure(root, steps, name) {
    const step = steps.steps[name];
    if (!step) throw Error(`unknown step ${name}`);
    const inputFiles = digests(root, step.inputs);
    const tokens = tokensOf(step);
    const needs = (step.needs ?? []).map(other => {
        const stamp = readStamp(root, steps, other);
        return `needs:${other}:${stamp ? stamp.inputs : 'no-stamp'}`;
    });
    // A step may instead depend on what another step produced (`needsOutputs`): it then reruns only when those bytes change.
    const needsOutputs = (step.needsOutputs ?? []).map(other => {
        const stamp = readStamp(root, steps, other);
        return `needs-outputs:${other}:${stamp ? stamp.outputs : 'no-stamp'}`;
    });
    const inputs = combine(inputFiles, [`step:${name}`, ...tokens.map(token => `token:${token.command}=${token.value}`), ...needs, ...needsOutputs]);
    const outputFiles = digests(root, step.outputs ?? [], {outputs: true});
    return {inputs, inputFiles, tokens, needs: [...needs, ...needsOutputs], outputs: combine(outputFiles), outputFiles};
}

export function check(root, steps, name, {force = false} = {}) {
    if (force) return {fresh: false, reason: 'forced (--force)'};
    const stamp = readStamp(root, steps, name);
    if (!stamp) return {fresh: false, reason: 'no stamp yet'};
    const now = measure(root, steps, name);
    if (now.inputs !== stamp.inputs) {
        const changed = [];
        for (const [path, digest] of now.inputFiles) if (stamp.files?.[path] !== digest) changed.push(path);
        for (const path of Object.keys(stamp.files ?? {})) if (!now.inputFiles.has(path)) changed.push(path + ' (removed)');
        const detail = changed.length ? `${changed.length} file${changed.length === 1 ? '' : 's'} changed: ${changed.slice(0, 3).join(', ')}${changed.length > 3 ? ', ...' : ''}`
            : 'a tool version or a step it needs changed';
        return {fresh: false, reason: 'inputs changed, ' + detail, inputs: now.inputs};
    }
    if (now.outputs !== stamp.outputs) {
        const changed = [];
        for (const [path, digest] of now.outputFiles) if (stamp.outputFiles?.[path] !== digest) changed.push(path);
        for (const path of Object.keys(stamp.outputFiles ?? {})) if (!now.outputFiles.has(path)) changed.push(path + ' (removed)');
        return {fresh: false, reason: `outputs changed, ${changed.length} file${changed.length === 1 ? '' : 's'}: ${changed.slice(0, 3).join(', ')}${changed.length > 3 ? ', ...' : ''}`, inputs: now.inputs};
    }
    return {fresh: true, reason: `inputs ${now.inputs.slice(0, 10)}, ${now.inputFiles.size} files; outputs ${now.outputs.slice(0, 10)}, ${now.outputFiles.size} files`, inputs: now.inputs};
}

export function write(root, steps, name) {
    const now = measure(root, steps, name);
    const stamp = {
        step: name,
        inputs: now.inputs,
        outputs: now.outputs,
        tokens: now.tokens,
        needs: now.needs,
        written: new Date().toISOString(),
        files: Object.fromEntries(now.inputFiles),
        outputFiles: Object.fromEntries(now.outputFiles),
    };
    const target = stampPath(root, steps, name);
    mkdirSync(dirname(target), {recursive: true});
    writeFileSync(target + '.tmp', JSON.stringify(stamp) + '\n');
    renameSync(target + '.tmp', target);
    return stamp;
}

// Brings a directory to the files of another: changed files are copied, and files the manifest says an
// earlier sync wrote but this one does not are removed. Nothing else in the target is touched.
export function sync(root, froms, to, manifestFile) {
    const targetBase = relative(root, resolve(root, to)).split(sep).join('/');
    const wrote = [];
    let copied = 0;
    for (const from of froms) {
        const base = relative(root, resolve(root, from)).split(sep).join('/');
        for (const file of walkAll(root, base)) {
            const name = file.slice(base.length + 1);
            const destination = join(root, targetBase, name);
            const same = lstatSyncSafe(destination)?.isFile() && sha256(readFileSync(destination)) === sha256(readFileSync(join(root, file)));
            if (!same) {
                mkdirSync(dirname(destination), {recursive: true});
                rmSync(destination, {force: true});
                copyFileSync(join(root, file), destination);
                copied++;
            }
            if (!wrote.includes(targetBase + '/' + name)) wrote.push(targetBase + '/' + name);
        }
    }
    const manifest = resolve(root, manifestFile);
    let removed = 0;
    if (existsSync(manifest)) {
        const now = new Set(wrote);
        for (const old of readFileSync(manifest, 'utf8').split('\n').filter(Boolean))
            if (!now.has(old) && lstatSyncSafe(join(root, old))) { rmSync(join(root, old), {force: true}); removed++; }
    }
    mkdirSync(dirname(manifest), {recursive: true});
    writeFileSync(manifest, wrote.sort().join('\n') + '\n');
    return {files: wrote.length, copied, removed};
}

function main(argv) {
    const [command, ...rest] = argv;
    const options = {};
    const positional = [];
    for (let at = 0; at < rest.length; at++) {
        const argument = rest[at];
        if (argument === '--force') options.force = true;
        else if (argument.startsWith('--')) {
            const value = rest[++at];
            if (value === undefined) fail(argument + ' needs a value');
            if (argument === '--from') (options.from ??= []).push(value); else options[argument.slice(2)] = value;
        }
        else positional.push(argument);
    }
    const root = resolve(options.root ?? defaultRoot);
    const steps = () => loadSteps(resolve(options.steps ?? join(here, 'steps.json')));
    try {
        switch (command) {
            case 'check': {
                const result = check(root, steps(), positional[0], {force: options.force});
                console.log(`${positional[0]}: ${result.fresh ? 'up to date' : 'stale'} (${result.reason})`);
                process.exit(result.fresh ? 0 : 1);
                break;
            }
            case 'write': {
                const stamp = write(root, steps(), positional[0]);
                console.log(`${positional[0]}: stamped (inputs ${stamp.inputs.slice(0, 10)}, outputs ${stamp.outputs.slice(0, 10)})`);
                break;
            }
            case 'hash': console.log(measure(root, steps(), positional[0]).inputs); break;
            case 'list': console.log(Object.keys(steps().steps).join('\n')); break;
            case 'sync': {
                if (!options.from || !options.to || !options.manifest) fail('sync needs --from, --to and --manifest');
                const result = sync(root, options.from, options.to, options.manifest);
                console.log(`synced ${options.to}: ${result.files} files, ${result.copied} copied, ${result.removed} removed`);
                break;
            }
            default: fail('usage: stamp.mjs <check|write|hash|list|sync> ...');
        }
    } catch (error) {
        fail(error.message);
    }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) main(process.argv.slice(2));
