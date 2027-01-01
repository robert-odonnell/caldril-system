// The registered generator replaces seed files. Build them under a disposable
// root that holds the seeds it keeps, then check the complete file set and bytes against the checkout.
import { execFileSync } from 'node:child_process';
import { cpSync, mkdtempSync, readFileSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';

const root = fileURLToPath(new URL('../../', import.meta.url));
const temp = mkdtempSync(join(tmpdir(), 'caldril-seeds-'));
const seeds = 'components/caldril-vm/tests/fuzz/seeds';
try {
    const windows = process.platform === 'win32';
    const script = 'scripts/vm/fuzz-seeds.' + (windows ? 'ps1' : 'sh');
    const inputs = ['scripts/lib', script, seeds,
        ...['matrix', 'state-machine', 'dynamic-programming', 'big-decimal'].map(name =>
            'components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Programs/' + name)];
    for (const relative of inputs)
        cpSync(join(root, relative), join(temp, relative), {recursive: true});
    const compiler = join(root, 'bin', windows ? 'caldril-compile.exe' : 'caldril-compile');
    const args = windows ? ['-NoProfile', '-File', join(temp, script), '-Compiler', compiler] : [join(temp, script), '--compiler', compiler];
    execFileSync(windows ? 'pwsh' : 'bash', args, {cwd: temp, stdio: 'inherit'});
    const modules = dir => readdirSync(join(dir, seeds), {recursive: true}).filter(p => p.endsWith('.rmod')).sort();
    const built = modules(temp);
    assert.deepEqual(built, modules(root), 'Generated and checked-in seed inventories differ');
    for (const path of built) {
        if (!readFileSync(join(temp, seeds, path)).equals(readFileSync(join(root, seeds, path))))
            throw Error('Regenerated fuzz seed differs: ' + path);
    }
    console.log(built.length, 'fuzz seed modules matched');
} finally {
    rmSync(temp, {recursive: true, force: true});
}
