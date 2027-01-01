// Run each selected group once with the current checkout's builds.
import {spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {layoutOf} from '../dev/layout.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const groups = JSON.parse(readFileSync(new URL('./fast.json', import.meta.url)));
// It counts the passes, so none may be skipped as recorded.
const env = {...process.env, RILL_TEST_TIER: 'all', RILL_TEST_FORCE: '1', CTEST_NO_TESTS_ACTION: 'error'};
for (const key of ['RL_REGISTRY', 'RILL_TS_PROGRAMS_RECORD', 'RILL_TS_KEEP_DIR', 'RILL_TS_PROGRAMS_DUMP', 'CALDRIL_RUN_PATH'])
    delete env[key];

const seconds = start => ((performance.now() - start) / 1000).toFixed(2) + 's';
const start = performance.now();
const layout = layoutOf(root);
console.log('LAYOUT', layout.kind, {dev: 'bin/ is the dev layout (rl run dev.build)', packaged: 'bin/ is the packaged layout (rl run package.build)',
    none: 'bin/ has neither layout: run rl run dev.build or package.build'}[layout.kind]);
if (layout.kind === 'none' || layout.stale.length) {
    for (const entry of layout.stale) console.error('STALE', entry);
    console.error(layout.stale.length ? 'FAIL layout: the dev layout is out of date; run rl run dev.build' : 'FAIL layout: no toolchain in bin/');
    process.exit(1);
}
const scratch = mkdtempSync(join(tmpdir(), 'caldril-fast-'));
try {
    for (const group of groups)
        console.log('SELECT', group.id, group.tests?.map(([filter]) => filter).join(' | ') ?? group.argv.join(' '));
    for (const {id, project, tests, argv} of groups) {
        const since = performance.now();
        const trx = id + '.trx';
        const args = argv ?? ['dotnet', 'test', 'tests/' + project, '--no-build', '--filter',
            tests.map(([filter]) => '(' + filter + ')').join('|'), '--results-directory', scratch,
            '--logger', 'trx;LogFileName=' + trx];
        const result = spawnSync(args[0], args.slice(1), {
            cwd: project ? join(root, 'components/caldril-compiler') : root,
            // ProgramRuns starts neighboring programs with six or more visible processors.
            env: id === 'typescript' ? {...env, DOTNET_PROCESSOR_COUNT: '1'} : env,
            encoding: 'utf8', maxBuffer: 16 << 20
        });
        try {
            if (result.error) throw result.error;
            if (result.status !== 0) throw Error('exit ' + (result.status ?? result.signal));
            if (project) {
                const report = readFileSync(join(scratch, trx), 'utf8');
                const passed = Number(/<Counters\b[^>]*\bpassed="(\d+)"/.exec(report)?.[1]);
                if (passed !== tests.length) throw Error('expected ' + tests.length + ' passes, saw ' + passed);
            }
            console.log('PASS', id, seconds(since));
        } catch (error) {
            console.error('FAIL', id, seconds(since), error.message);
            console.error((result.stdout ?? '') + (result.stderr ?? ''));
            process.exitCode = 1;
        }
    }
    console.log('TOTAL', seconds(start));
} finally {
    rmSync(scratch, {recursive: true, force: true});
}
