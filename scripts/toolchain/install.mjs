// CMP-DRIVER-008(8)
// The launchers share the publication and ownership rules. Node 24 is
// already part of the build toolchain on both platforms.
import {execFileSync} from 'node:child_process';
import {cpSync, lstatSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, readlinkSync,
    renameSync, rmdirSync, rmSync, symlinkSync, unlinkSync, writeFileSync} from 'node:fs';
import {delimiter, join, resolve, sep} from 'node:path';

const root = resolve(import.meta.dirname, '../..');
const windows = process.platform === 'win32';
const {managed, native} = JSON.parse(readFileSync(new URL('./commands.json', import.meta.url), 'utf8'));
const tools = [...managed, ...native];
const receipt = '.caldril-toolchain-install.json';
const revision = /^[0-9a-f]{40}$/;
const stat = path => lstatSync(path, {throwIfNoEntry: false});
const refuse = path => { throw new Error(`Refusing to replace an unmanaged path: ${path}`); };

function cleanCommit() {
    const git = (...args) => execFileSync('git', args, {cwd: root, encoding: 'utf8'});
    const commit = git('rev-parse', '--verify', 'HEAD').trim();
    const changes = git('status', '--porcelain', '--untracked-files=normal', '--ignore-submodules=none');
    if (changes || /^[+U-]/m.test(git('submodule', 'status', '--recursive')))
        throw new Error('Installation requires a clean checkout including all submodules. Commit or remove changes and check submodule pins.\n' + changes);
    return commit;
}

// Windows symlinks can require elevation. A .cmd launcher reads the commit
// from one atomically replaced file, then runs that version's real .exe.
function launcher(tool) {
    return windows ? [
        '@echo off',
        'setlocal DisableDelayedExpansion',
        'set "rillVersion="',
        'set /p "rillVersion="<"%~dp0..\\share\\caldril\\current" || exit /b 1',
        `"%~dp0..\\share\\caldril\\%rillVersion%\\${tool}.exe" %*`,
        'exit /b %errorlevel%', ''
    ].join('\r\n') : `../share/caldril/current/${tool}`;
}

function target(path) {
    const info = stat(path);
    if (windows && info?.isFile()) return readFileSync(path, 'utf8');
    if (!windows && info?.isSymbolicLink()) return readlinkSync(path);
}

function create(path, value) {
    if (windows) writeFileSync(path, value, {flag: 'wx'});
    else symlinkSync(value, path);
}

// CMP-DRIVER-008(9). A junction needs no elevation. It is for programs that
// need a directory of real executables; the launchers read `current`, whose
// replacement is atomic, and a junction's is not.
export function point(link, directory) {
    if (stat(link)?.isSymbolicLink()) {
        if (resolve(readlinkSync(link)) === resolve(directory)) return;
        unlinkSync(link);
    }
    symlinkSync(directory, link, 'junction');
}

function layout(prefix) {
    const bin = join(prefix, 'bin');
    const home = join(prefix, 'share/caldril');
    for (const path of [bin, join(prefix, 'share'), home]) {
        const info = stat(path);
        if (info && !info.isDirectory()) refuse(path);
    }
    const versions = new Map();
    for (const name of stat(home) ? readdirSync(home) : []) {
        const directory = join(home, name);
        const file = join(directory, receipt);
        if (!revision.test(name) || !stat(directory)?.isDirectory() || !stat(file)?.isFile()) continue;
        const record = JSON.parse(readFileSync(file, 'utf8'));
        if (record.commit === name && Array.isArray(record.files)) versions.set(name, record.files);
    }
    const links = tools.map(tool => [join(bin, tool + (windows ? '.cmd' : '')), launcher(tool)]);
    return {bin, home, versions, links, current: join(home, 'current'), latest: join(home, 'latest')};
}

function checkPackage(directory) {
    const required = [...tools.map(tool => tool + (windows ? '.exe' : '')),
        windows ? 'caldril_host.dll' : 'libcaldril_host.so', 'std/Caldril.TypeScript.Runtime.rhil', 'typescript/lib.es5.d.ts',
        'typescript/caldril/lib.profile.d.ts', 'typescript/caldril/Caldril.TypeScript.Runtime/console.ts'];
    for (const name of required) {
        const path = join(directory, name);
        if (!stat(path)?.isFile()) throw new Error(`Missing package file: ${path}`);
    }
}

export function install(prefix, commit, build, verify) {
    if (!revision.test(commit)) throw new Error('Expected a full Git commit');
    const {bin, home, versions, links, current, latest} = layout(prefix);
    // package.build replaces bin/ entirely. A prefix there would lose
    // its previous installation even if this build failed.
    const output = join(root, 'bin');
    if (bin === output || bin.startsWith(output + sep))
        throw new Error(`Choose a prefix outside the package build output: ${output}`);
    const destination = join(home, commit);
    function preflight() {
        if (stat(current) && !versions.has(target(current))) refuse(current);
        if (stat(destination) && !versions.has(commit)) refuse(destination);
        for (const [path, value] of links) {
            if (stat(path) && (!versions.size || target(path) !== value)) refuse(path);
        }
        if (windows) {
            if (stat(latest) && !(versions.size && stat(latest).isSymbolicLink())) refuse(latest);
            for (const tool of tools) {
                for (const suffix of ['', '.exe', '.com', '.bat', '.ps1']) {
                    const path = join(bin, tool + suffix);
                    if (stat(path)) refuse(path);
                }
            }
        }
    }
    preflight();
    const installed = versions.has(commit);
    const alreadyCurrent = installed && target(current) === commit;
    const restored = [];
    if (!installed) console.log(`Installing Caldril ${commit} in ${destination}. A Release build takes several minutes.`);
    const source = installed ? null : build();
    mkdirSync(home, {recursive: true});
    mkdirSync(bin, {recursive: true});
    // Same filesystem for both renames. Even SIGKILL during the copy
    // leaves only a hidden staging directory, never a partial commit.
    const stage = mkdtempSync(join(home, '.install-'));
    try {
        const copy = join(stage, 'package');
        if (source) {
            cpSync(source, copy, {recursive: true, verbatimSymlinks: true});
            checkPackage(copy);
            const files = readdirSync(copy, {recursive: true});
            writeFileSync(join(copy, receipt), JSON.stringify({commit, files}), {flag: 'wx'});
        } else {
            checkPackage(destination);
        }
        verify();
        preflight();
        if (source) renameSync(copy, destination);
        for (const [path, value] of links) {
            if (!stat(path)) {
                create(path, value);
                if (versions.size) restored.push(path);
            } else if (!versions.size || target(path) !== value) refuse(path);
        }
        if (!alreadyCurrent) {
            const next = join(stage, 'current');
            create(next, commit);
            renameSync(next, current);
        }
        if (windows) point(latest, destination);
    } finally {
        rmSync(stage, {recursive: true, force: true});
    }
    const repairs = restored.length ? ` Restored missing command links: ${restored.join(', ')}.` : '';
    let message;
    if (alreadyCurrent) message = `Caldril ${commit} is already installed and current. Nothing was built.${repairs}`;
    else if (installed) message = `Switched to Caldril ${commit} without building.${repairs}`;
    else message = `Installed Caldril ${commit} in ${destination}.${repairs}`;
    const normalize = path => windows ? resolve(path).toLowerCase() : resolve(path);
    if (!process.env.PATH.split(delimiter).some(path => path && normalize(path) === normalize(bin))) {
        console.log(`${message} To add the commands to PATH, put this line in your shell profile:`);
        console.log(windows ? `$env:Path = '${bin.replaceAll("'", "''")};' + $env:Path`
            : `export PATH='${bin.replaceAll("'", "'\\''")}':"$PATH"`);
    } else console.log(message);
}

// Walk actual directory entries, never a path from a receipt or a link
// substituted for a directory. Preserve files added after installation.
function removePackage(directory, entries, kept, parent = '') {
    for (const name of readdirSync(directory)) {
        const relative = join(parent, name);
        const path = join(directory, name);
        if (!entries.has(relative)) kept.push(path);
        else if (stat(path).isDirectory()) removePackage(path, entries, kept, relative);
        else unlinkSync(path);
    }
    if (!readdirSync(directory).length) rmdirSync(directory);
}

export function uninstall(prefix) {
    const {versions, links, home, current, latest} = layout(prefix);
    const kept = [];
    let commands = 0;
    for (const [path, value] of links) {
        if (versions.size && target(path) === value) {
            unlinkSync(path);
            commands++;
        } else if (stat(path)) kept.push(path);
    }
    if (versions.size && versions.has(target(current))) unlinkSync(current);
    else if (stat(current)) kept.push(current);
    if (windows && stat(latest)) {
        if (versions.size && stat(latest).isSymbolicLink()) unlinkSync(latest);
        else kept.push(latest);
    }
    for (const [commit, files] of versions)
        removePackage(join(home, commit), new Set([...files, receipt]), kept);
    const count = (n, noun) => `${n} ${noun}${n === 1 ? '' : 's'}`;
    if (versions.size) console.log(`Removed ${count(commands, 'Caldril command')} and ${count(versions.size, 'version')} from ${prefix}.`);
    else console.log(`No Caldril toolchain is installed under ${prefix}.`);
    if (kept.length) console.log(`Kept files the installer did not create: ${kept.join(', ')}`);
}

if (import.meta.main) {
    try {
        const [action, directory] = process.argv.slice(2);
        if (process.argv.length !== 4 || !['install', 'uninstall'].includes(action))
            throw new Error('Expected install or uninstall and a prefix');
        const prefix = resolve(directory);
        if (action === 'uninstall') uninstall(prefix);
        else {
            const commit = cleanCommit();
            install(prefix, commit, () => {
                execFileSync('rl', ['run', 'package.build', '--', '--config', 'release'], {cwd: root, stdio: 'inherit'});
                return join(root, 'bin');
            }, () => {
                if (cleanCommit() !== commit) throw new Error('The checkout changed during installation');
            });
        }
    } catch (error) {
        console.error('error:', error.message);
        process.exitCode = 1;
    }
}
