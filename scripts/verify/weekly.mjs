// The scheduled checkout supplies main. A dirty worktree or another checked-out
// branch cannot change the files selected by git clone --branch main.
import {spawnSync} from 'node:child_process';
import {closeSync, mkdirSync, mkdtempSync, openSync, rmSync, writeSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';

const root = fileURLToPath(new URL('../../', import.meta.url));
export function weekly(source = root, reports = '/work/caldril/verify-reports', environment = process.env) {
    mkdirSync(reports, {recursive: true});
    const stamp = new Date().toISOString().replaceAll(':', '-');
    const report = join(reports, stamp + '-' + process.pid + '.log');
    const fd = openSync(report, 'wx');
    const log = line => writeSync(fd, line + '\n');
    const env = {...environment};
    for (const key of ['RL_REGISTRY', 'RILL_TS_PROGRAMS_RECORD', 'RILL_TS_KEEP_DIR', 'RILL_TS_PROGRAMS_DUMP',
        'RILL_TS_STD_DIR', 'CALDRIL_RUN_PATH']) delete env[key];
    let clone;
    function run(...args) {
        log('RUN ' + args.join(' '));
        const result = spawnSync(args[0], args.slice(1), {cwd: clone, env, stdio: ['ignore', fd, fd]});
        const ok = result.status === 0;
        log((ok ? 'PASS ' : 'FAIL ') + args.join(' ') + (ok ? '' : ' (' + (result.error ?? result.signal ?? result.status) + ')'));
        return ok;
    }
    try {
        console.log('Weekly verification report', report);
        log('Started ' + new Date().toISOString());
        clone = mkdtempSync(join(tmpdir(), 'caldril-weekly-'));
        if (!run('git', 'clone', '--no-local', '--single-branch', '--branch', 'main', '--', source, '.')) return false;
        if (!run('git', 'rev-parse', 'HEAD')) return false;
        if (!run('git', 'submodule', 'update', '--init')) return false;
        const repo = run('rl', 'run', 'repo.verify', '--with-wasm');
        const affected = run('rl', 'run', 'verify.affected', '--', '--all');
        return repo && affected;
    } finally {
        try {
            if (clone) rmSync(clone, {recursive: true, force: true});
        } finally {
            log('Finished ' + new Date().toISOString());
            closeSync(fd);
        }
    }
}
if (import.meta.main && !weekly()) process.exitCode = 1;
