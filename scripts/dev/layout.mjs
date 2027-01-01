import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {check, loadSteps} from './stamp.mjs';

// Which layout of bin/ these tests run against: the dev layout (rl run dev.build), the packaged one
// (rl run package.build) or neither. A dev layout whose stamps no longer match its inputs is stale, and
// the tests would run against old builds, so it fails here instead.
export function layoutOf(directory) {
    const marker = join(directory, 'bin', '.dev', 'layout');
    if (existsSync(marker)) {
        const steps = loadSteps(join(directory, 'scripts', 'dev', 'steps.json'));
        const stale = [];
        for (const name of Object.keys(steps.steps)) {
            if (name === 'wasm-compiler' && !existsSync(join(directory, steps.stampDirectory, name + '.json'))) continue;
            const result = check(directory, steps, name);
            if (!result.fresh) stale.push(`${name} (${result.reason})`);
        }
        return {kind: 'dev', stale};
    }
    if (existsSync(join(directory, 'bin', 'caldril-compile'))) return {kind: 'packaged', stale: []};
    return {kind: 'none', stale: []};
}
