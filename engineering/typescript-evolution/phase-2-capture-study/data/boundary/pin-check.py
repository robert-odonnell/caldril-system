#!/usr/bin/env python3
# Re-runs the task-boundary probes (native and WASM) in every cell-boundary mode and compares each result with the
# defined result recorded in task-boundary-pinned.json. Also runs the Caldril-source fiber cases in manual/x*.caldril.
# Usage: RILL_BIN=<toolchain dir> python3 pin-check.py      exit status 0 = everything matches
import json, os, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__))
B = os.environ.get('RILL_BIN', os.path.join(here, '..', 'bin-dev2'))
pinned = json.load(open(os.path.join(here, 'task-boundary-pinned.json')))
modes = {'off': {'RILL_CELL_COPY': '0'}, 'join': {'RILL_CELL_SYNC': 'join'}, 'yield': {'RILL_CELL_SYNC': 'yield'}, 'yield-resume': {'RILL_CELL_SYNC': 'yield+resume'}}
def one(x):
    if x['exit'] != 0:
        e = x['stderr'].strip().split('\n')[0]
        return (x['stdout'].strip() + ' ' if x['stdout'].strip() else '') + '[' + e[:60] + ']'
    return x['stdout'].strip()
bad = 0; checked = 0
for mode, env in modes.items():
    out = subprocess.run(['node', os.path.join(here, 'run.mjs'), '50-task-boundary'], env=dict(os.environ, RILL_BIN=B, **env), capture_output=True, text=True).stdout
    dec = json.JSONDecoder(); i = 0
    while True:
        while i < len(out) and out[i].isspace(): i += 1
        if i >= len(out): break
        r, i = dec.raw_decode(out, i)
        name = r['file'].split('/')[-1][:-3]
        got = ['refused ' + r['compiler']['diagnostic']['code']] * 2 if r['verdict'] == 'refused' else [one(r['native']), one(r['wasm'])]
        for vm, g in zip(('native', 'wasm'), got):
            checked += 1
            if g != pinned[name][mode]:
                bad += 1; print(f'MISMATCH {name} {mode} {vm}: got {g!r}, pinned {pinned[name][mode]!r}')
manual = {'x1-fiber-join-twice-and-unjoined': {'off': '42 42 7 2', 'join': '1 42 7 1', 'yield': '42 42 7 2', 'yield-resume': '42 42 7 2'},
          'x2-fiber-cancelled': {'off': '11 111', 'join': '1 111', 'yield': '11 111', 'yield-resume': '11 111'},
          'x3-fiber-faults-unjoined': {'off': '111', 'join': '1', 'yield': '11', 'yield-resume': '11'}}
with tempfile.TemporaryDirectory() as tmp:
    for name, want in manual.items():
        rmod = os.path.join(tmp, name + '.rmod')
        subprocess.run([B + '/caldril-compile', 'compile', os.path.join(here, 'manual', name + '.caldril'), '-o', rmod], env=dict(os.environ, RILL_CAPTURE_STUDY_LET_MUT_IS_REF='1'), capture_output=True)
        for mode, env in modes.items():
            e = dict(os.environ, RILL_BIN=B, **env)
            nat = ' '.join(subprocess.run([B + '/caldril-run', rmod, '--module-path', B + '/std', '--allow', 'console'], env=e, capture_output=True, text=True).stdout.split())
            wasm = ' '.join(subprocess.run(['node', os.path.join(here, 'wasm-run.mjs'), rmod], env=e, capture_output=True, text=True).stdout.split())
            for vm, g in (('native', nat), ('wasm', wasm)):
                checked += 1
                if g != want[mode]:
                    bad += 1; print(f'MISMATCH {name} {mode} {vm}: got {g!r}, pinned {want[mode]!r}')
print(f'{checked} results checked, {bad} mismatches')
sys.exit(1 if bad else 0)
