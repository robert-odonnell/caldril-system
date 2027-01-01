import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { join, relative } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import createSdkConsumer from '../build/sdk-consumer.js';

const sdk = new URL('../sdk/', import.meta.url);
const manifest = JSON.parse(await readFile(new URL('caldril-sdk.json', sdk), 'utf8'));
const wasm = await readFile(new URL('../build/sdk-consumer.wasm', import.meta.url));

test('the SDK manifest lists every file and reports the linked Host ABI', async () => {
    const entries = await readdir(sdk, { recursive: true, withFileTypes: true });
    const paths = entries.filter(entry => entry.isFile())
        .map(entry => relative(fileURLToPath(sdk), join(entry.parentPath, entry.name)));
    assert.deepEqual(paths.sort(), manifest.files);
    for (const repository of ['caldril-system', 'caldril-vm']) {
        assert.match(manifest[repository].commit, /^[a-f0-9]{40}$/);
        assert.equal(typeof manifest[repository].dirty, 'boolean');
    }
    assert.match(manifest.emscriptenVersion, /^\d+\.\d+\.\d+$/);
    const vm = await createSdkConsumer({ wasmBinary: wasm });
    const [major, minor] = manifest.hostAbiVersion.split('.').map(Number);
    assert.equal(vm._rill_abi_version(), (major << 16) | minor);
});

test('the SDK host keeps browser exports, consumer settings and an extra verb', async () => {
    const vm = await createSdkConsumer({ wasmBinary: wasm });
    assert.equal(vm.HEAPU8.byteLength, 64 * 1024 * 1024);
    assert.equal(vm._sdk_register_service(), 0);
    const text = verb => vm.UTF8ToString(vm[`_rill_browser_${verb}`]());
    const opened = vm.ccall('rill_browser_open', 'number', ['string', 'string', 'string'],
        ['/program/library.rmod', '/program/std', 'console:write']);
    assert.equal(opened, 0, text('diagnostic'));
    try {
        assert.equal(vm._rill_browser_step(100_000), 3, text('report')); // Exited.
        assert.equal(vm._rill_browser_exit_code(), 69, text('report'));
        vm._rill_browser_take_output();
        const start = vm._rill_browser_output_data();
        const end = start + vm._rill_browser_output_length();
        assert.equal(new TextDecoder().decode(vm.HEAPU8.subarray(start, end)), 'sum 69\n');
    } finally {
        vm._rill_browser_close();
    }
});
