// Exercise the full weekly driver against a tiny main with two fixture registry commands.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {weekly} from './weekly.mjs';

test('weekly uses committed main, reports both gates after a failure and cleans the clone', t => {
    const dir = mkdtempSync(join(tmpdir(), 'weekly-fixture-'));
    t.after(() => rmSync(dir, {recursive: true, force: true}));
    const source = join(dir, 'source');
    const scripts = join(source, 'scripts');
    mkdirSync(scripts, {recursive: true});
    const git = (...args) => execFileSync('git', args, {cwd: source, encoding: 'utf8'}).trim();
    git('init', '-q', '-b', 'main');
    const commands = [['repo.verify', 'with-wasm'], ['verify.affected', 'all']].map(([id, option]) => {
        const sh = 'scripts/' + id + '.sh', ps1 = 'scripts/' + id + '.ps1';
        writeFileSync(join(source, sh), '#!/usr/bin/env bash\nnode check.mjs "$@"\n', {mode: 0o755});
        writeFileSync(join(source, ps1), 'param([switch] $' + (option === 'all' ? 'All' : 'WithWasm') +
            ')\nnode check.mjs --' + option + '\nexit $LASTEXITCODE\n');
        return {id, sh, ps1, title: id, description: id, platforms: ['linux', 'windows'],
            options: [{name: option, type: 'switch', description: option}]};
    });
    writeFileSync(join(scripts, 'registry.json'), JSON.stringify({schemaVersion: 1, name: 'fixture', root: '..', scripts: commands}));
    writeFileSync(join(source, 'check.mjs'), `
        console.log('fixture directory ' + process.cwd());
        console.log('fixture flag ' + process.argv[2]);
        if (process.argv[2] === '--with-wasm') process.exit(7);
    `);
    git('add', '.');
    git('-c', 'user.name=Fixture', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'Fixture');
    const main = git('rev-parse', 'HEAD');
    git('switch', '-qc', 'topic');
    writeFileSync(join(source, 'check.mjs'), 'throw Error("wrong checkout")');
    git('-c', 'user.name=Fixture', '-c', 'user.email=test@example.invalid', 'commit', '-qam', 'Topic');
    const reports = join(dir, 'reports');
    assert.equal(weekly(source, reports, {...process.env, RL_REGISTRY: 'missing.json'}), false);
    const [report] = readdirSync(reports);
    assert.match(report, /^\d{4}-\d\d-\d\dT/);
    const log = readFileSync(join(reports, report), 'utf8');
    assert.ok(log.includes(main));
    assert.match(log, /fixture flag --with-wasm[\s\S]*FAIL rl run repo.verify/);
    assert.match(log, /fixture flag --all[\s\S]*PASS rl run verify.affected/);
    const clone = /fixture directory (.+)/.exec(log)[1].trim();
    assert.notEqual(clone, source);
    assert.equal(existsSync(clone), false);
});
