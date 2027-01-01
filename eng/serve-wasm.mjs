// A static server for the browser bundle.
//
// The bundle must be served over HTTP rather than opened from disk: a page
// that fetches its own toolchain, instantiates WebAssembly, and starts a
// module worker can do none of those from a file:// origin. This is the
// smallest thing that serves it correctly, with no dependencies to install.
//
//   npm run dev                 serve bin/wasm on http://127.0.0.1:8080
//   npm run dev -- --port 9000  somewhere else
//   npm run dev -- --root path  something other than bin/wasm
//
// It serves the bundle where it lies rather than copying or watching it, so
// rebuilding with eng/build-wasm.ps1 while this is running is enough; the
// page picks the new bundle up on a reload.

import { createServer } from 'node:http';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, join, normalize, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

// What the bundle is made of. A type the browser does not recognise is not a
// detail here: a module served as text/plain will not import, and a wasm file
// served as anything but application/wasm will not stream-compile.
const TYPES = new Map(Object.entries({
    '.html': 'text/html; charset=utf-8',
    '.js': 'text/javascript; charset=utf-8',
    '.mjs': 'text/javascript; charset=utf-8',
    '.json': 'application/json; charset=utf-8',
    '.wasm': 'application/wasm',
    '.css': 'text/css; charset=utf-8',
    '.svg': 'image/svg+xml',
    '.ico': 'image/x-icon',
    // The Caldril files the pages fetch: source to compile, modules to run, and
    // whatever a program reads as its data.
    '.ts': 'text/plain; charset=utf-8',
    '.rmod': 'application/octet-stream',
    '.dat': 'application/octet-stream',
}));

const repositoryRoot = resolve(fileURLToPath(new URL('..', import.meta.url)));
const options = parseArguments(process.argv.slice(2));
const root = resolve(repositoryRoot, options.root ?? join('bin', 'wasm'));

try {
    const entry = await stat(root);
    if (!entry.isDirectory())
        throw new Error('not a directory');
} catch {
    console.error(`There is no bundle at ${root}.`);
    console.error('Build one first: pwsh -NoProfile -File eng/build-wasm.ps1');
    process.exit(1);
}

const server = createServer(async (request, response) => {
    const url = new URL(request.url, 'http://localhost');
    const file = resolveWithin(root, decodeURIComponent(url.pathname));
    if (file === null) {
        send(response, 403, 'Forbidden');
        return;
    }

    try {
        let target = file;
        const entry = await stat(target);
        if (entry.isDirectory())
            target = join(target, 'index.html');

        const body = createReadStream(target);
        body.on('error', () => send(response, 404, 'Not found'));
        body.once('open', () => {
            response.writeHead(200, {
                'Content-Type': TYPES.get(extname(target).toLowerCase())
                    ?? 'application/octet-stream',
                // A bundle that is being rebuilt underneath the browser is the
                // normal case here, so nothing is worth keeping.
                'Cache-Control': 'no-store',
            });
        });
        body.pipe(response);
    } catch {
        send(response, 404, `Not found: ${url.pathname}`);
    }
});

server.listen(options.port, options.host, () => {
    console.log(`Serving ${root}`);
    console.log(`  http://${options.host}:${options.port}/`);
    console.log(`  http://${options.host}:${options.port}/typescript.html`);
});

function send(response, status, message) {
    response.writeHead(status, { 'Content-Type': 'text/plain; charset=utf-8' });
    response.end(`${message}\n`);
}

// A path that climbs out of the bundle is refused rather than clamped, so a
// request can never name a file this server was not pointed at.
function resolveWithin(directory, pathname) {
    const candidate = resolve(directory, `.${normalize(pathname)}`);
    return candidate === directory || candidate.startsWith(directory + sep)
        ? candidate
        : null;
}

function parseArguments(argv) {
    const parsed = { port: Number(process.env.PORT) || 8080, host: '127.0.0.1' };
    for (let index = 0; index < argv.length; index += 1) {
        switch (argv[index]) {
            case '--port':
                parsed.port = Number(argv[++index]);
                break;
            case '--host':
                parsed.host = argv[++index];
                break;
            case '--root':
                parsed.root = argv[++index];
                break;
            default:
                console.error(`Unknown argument: ${argv[index]}`);
                process.exit(2);
        }
    }
    return parsed;
}
