// Compare each captured native run with a fresh browser VM: stdout byte for byte, and the exit code.
// <name>.run.json says how the program was run: its grants, arguments and input, its exit code and its
// errors. A run without one had the console and spawn, and only its output is compared.
import { execFile } from 'node:child_process';
import { readFile, readdir } from 'node:fs/promises';
import { basename, dirname, join, relative, sep } from 'node:path';
import { promisify } from 'node:util';

export async function inventory(dir) {
    const result = [];
    for (const entry of await readdir(dir, {withFileTypes: true})) {
        const path = join(dir, entry.name);
        if (entry.isDirectory() && !/\.(refs|files)$/.test(entry.name)) result.push(...await inventory(path));
        if (entry.isFile() && entry.name.endsWith('.rmod')) result.push(path);
    }
    return result.sort();
}

// Every file under a directory, by its path relative to it. None for a directory that is not there.
async function contents(dir) {
    const files = await readdir(dir, {withFileTypes: true, recursive: true}).catch(error => { if (error.code === 'ENOENT') return []; throw error; });
    const result = {};
    for (const file of files) {
        if (!file.isFile()) continue;
        const path = join(file.parentPath, file.name);
        result[relative(dir, path).split(sep).join('/')] = await readFile(path);
    }
    return result;
}

async function nativeRun(stem) {
    const text = await readFile(stem + '.run.json', 'utf8').catch(error => { if (error.code === 'ENOENT') return null; throw error; });
    return text === null ? {exitCode: null, allow: ['console', 'spawn'], arguments: [], input: null, error: ''} : JSON.parse(text);
}

async function compare(path) {
    const {RillRuntime} = await import('../../bin/wasm/caldril-runtime.js');
    const {default: createVM} = await import('../../bin/wasm/caldril-vm.js');
    const bundle = new URL('../../bin/wasm/', import.meta.url);
    const errors = [];
    const stem = path.slice(0, -'.rmod'.length);
    const native = await nativeRun(stem);
    const vm = await createVM({noInitialRun: true, wasmBinary: await readFile(new URL('caldril-vm.wasm', bundle)),
        print: () => {}, printErr: text => errors.push(text)});
    for (const dir of ['/caldril', '/caldril/std', '/run']) vm.FS.mkdir(dir);

    const refs = await contents(stem + '.refs');
    for (const name of await readdir(dirname(path))) {
        if (name.endsWith('.rmod.lib')) refs[basename(name, '.lib')] = await readFile(join(dirname(path), name));
    }
    const runtime = new RillRuntime(vm, [], errors);
    if (native.input !== null) runtime.writeInput(native.input);
    runtime.endInput();
    // TS-TEXT-009(3). A host supplies a seed only when the native run recorded one.
    const result = await runtime.run(await readFile(path), {
        allow: native.allow, seed: native.seed, references: refs, files: await contents(stem + '.files'),
    });
    // A module that this VM refuses to load must be refused by the native VM too, for the same reason. The
    // two hosts give a refusal their own exit codes.
    const refusal = result.steps ? null : result.error.match(/vm\.load: .*/)?.[0] ?? result.error;
    const same = refusal !== null ? native.exitCode !== 0 && native.error.includes(refusal) : native.exitCode === null || result.exitCode === native.exitCode;
    if (!same || !Buffer.from(result.output).equals(await readFile(stem + '.native.txt')))
        throw Error(`WASM differs for ${path}: exit code ${result.exitCode}, native ${native.exitCode}\n${result.error}`);
}

if (import.meta.main) {
    if (process.argv[2]) await compare(process.argv[2]);
    else {
        const modules = await inventory(process.env.RILL_TS_KEEP_DIR);
        if (!modules.length) throw Error('No native modules captured for parity.');
        const queue = modules.values();
        const failures = [], skipped = [];
        async function worker() {
            for (const path of queue) {
                // The browser host gives a program no arguments (HOST-WASM-STEP).
                if ((await nativeRun(path.slice(0, -'.rmod'.length))).arguments.length) {
                    skipped.push(basename(path));
                    continue;
                }
                try {
                    await promisify(execFile)(process.execPath, [import.meta.filename, path], {timeout: 30 * 60_000});
                } catch (error) {
                    console.error(path, error.message);
                    failures.push(path);
                }
            }
        }
        await Promise.all(Array.from({length: Math.min(8, modules.length)}, worker));
        if (skipped.length) console.log('Not compared, for they take arguments:', skipped.join(', '));
        console.log('Native = WASM:', modules.length - failures.length - skipped.length, '/', modules.length - skipped.length);
        if (failures.length) process.exitCode = 1;
    }
}
