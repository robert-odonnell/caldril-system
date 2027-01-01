#!/usr/bin/env node
// Runs every probe under probes/<area>/*.ts through tsc, caldril-compile, the native VM, the wasm VM and Node,
// and writes one JSON line per probe to results.jsonl.
// Usage: node run.mjs [substring-filter]   (with a filter, prints rows instead of rewriting results.jsonl)
import { readdirSync, readFileSync, writeFileSync, mkdirSync, existsSync, rmSync } from "node:fs";
import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const W = "/work/investigations/caldril-ts-evolution-20261126";
const BIN = process.env.RILL_BIN ?? `${W}/capture-study/caldril-proto/bin`;
const TSC = `${W}/scratch/ts7/node_modules/.bin/tsc`;
const TSC_FLAGS = ["--noEmit", "--strict", "--target", "esnext", "--module", "esnext", "--lib", "esnext"];
const filter = process.argv[2] ?? "";
const JOBS = 5;
const RUN_TIMEOUT = 30000; // a probe that has not finished in 30 s is recorded as a timeout (hang)
const out = join(here, process.env.RILL_BUILD ?? "build");
mkdirSync(out, { recursive: true });

const sh = (cmd, args, opts = {}) => new Promise(resolve => {
  execFile(cmd, args, { encoding: "utf8", timeout: 120000, maxBuffer: 64 << 20, ...opts }, (error, stdout, stderr) => {
    const code = !error ? 0 : typeof error.code === "number" ? error.code : error.killed ? "timeout" : `signal:${error.signal ?? error.code}`;
    resolve({ code, out: stdout ?? "", err: stderr ?? "" });
  });
});
const clip = (s, n = 1500) => (s.length > n ? s.slice(0, n) + `…[+${s.length - n}]` : s);
const firstDiag = (text) => {
  const lines = text.split("\n");
  const line = lines.find(l => /^\s*error\b/i.test(l)) ?? lines.find(l => l.trim()) ?? "";
  const m = /error (CALDRIL\d+)\s*(?:\[[^\]]*\])?:\s*(.*)/.exec(line);
  return m ? { code: m[1], text: m[2] } : { code: null, text: line.trim() };
};
// Diagnostics carry [source#n@offset+length]; turn the first into line:col and the source text it covers.
function locate(src, text) {
  const m = /\[source#\d+@(\d+)\+(\d+)\]/.exec(text);
  if (!m) return null;
  const off = +m[1], len = +m[2];
  const before = src.slice(0, off);
  return { line: before.split("\n").length, col: off - before.lastIndexOf("\n"), text: src.slice(off, off + Math.min(len, 80)) };
}
// How a refusal reads to a TypeScript author. "source-level": names the TypeScript construct or uses TypeScript's own wording.
// "leaks-internal": mentions a Caldril type, a synthesised name or compiler-internal vocabulary. "generic": correct place, but the
// text does not say which construct is outside the subset (or mislabels it, e.g. "Unknown type 'Object'" for a global value).
function messageQuality(d) {
  const t = d.text;
  if (/\bi32\b|\bi64\b|\bf64\b|__ts_|lvalue|Caldril v1|template argument envelope|'main' is already declared|[A-Z][A-Za-z]+(Declaration|Type|Literal|Statement|Expression)\b (statement|type|expression)|value-bearing|GrantMissing/.test(t)) return "leaks-internal";
  if (/^Unknown type '(Object|JSON|Error|Promise|Reflect|Symbol|Proxy|Array|Number|any|unknown|this|Partial|Generator)'/.test(t)) return /'(any|unknown|Partial|this|Generator)'/.test(t) ? "source-level" : "generic";
  if (/has no (callable )?member with this name|Cannot find name|incompatible operand types|Narrow a union|common type|Cannot infer|conflicting type arguments|Only arrays support index access/.test(t)) return "generic";
  return "source-level";
}

const jobs = [];
for (const area of readdirSync(join(here, "probes")).sort())
  for (const file of readdirSync(join(here, "probes", area)).filter(f => f.endsWith(".ts")).sort())
    if (`probes/${area}/${file}`.includes(filter)) jobs.push({ area, file });

async function probe({ area, file }) {
  const rel = `probes/${area}/${file}`;
  const path = join(here, rel);
  const src = readFileSync(path, "utf8");
  const row = { area, file: rel, purpose: src.split("\n")[0].replace(/^\/\/\s*/, ""), sha256: createHash("sha256").update(src).digest("hex") };

  const tsc = await sh(TSC, [...TSC_FLAGS, join(here, "env.d.ts"), path]);
  row.tsc = { exit: tsc.code, output: clip(tsc.out + tsc.err, 600) };
  const node = await sh("node", [path], { cwd: dirname(path) });
  row.node = { exit: node.code, stdout: node.out, stderr: clip(node.err, 300) };

  const rmod = join(out, `${area}__${file.replace(/\.ts$/, ".rmod")}`);
  if (existsSync(rmod)) rmSync(rmod);
  const comp = await sh(`${BIN}/caldril-compile`, ["compile", "--level", "4", path, "-o", rmod]);
  row.compiler = { exit: comp.code, failingStage: null, diagnostic: null };
  if (comp.code !== 0 || !existsSync(rmod)) {
    const all = (comp.out + comp.err).trim();
    row.compiler.diagnostics = clip(all, 1200);
    row.compiler.diagnostic = firstDiag(all);
    row.compiler.location = locate(src, all);
    row.compiler.failingStage = "emit";
    for (const stage of ["parse", "bind", "hir", "tc", "mir"]) {
      const d = await sh(`${BIN}/caldril-compile`, ["dump", stage, path]);
      if (d.code !== 0) { row.compiler.failingStage = stage === "parse" ? "parse/elaboration" : stage; break; }
    }
    row.compiler.internal = !row.compiler.diagnostic.code || /internal compiler error|Unhandled exception|MIR verif|verification failed|RILL09\d\d/i.test(all);
    if (!row.compiler.internal) row.compiler.messageQuality = messageQuality(row.compiler.diagnostic);
  } else {
    const nat = await sh(`${BIN}/caldril-run`, [rmod, "--module-path", `${BIN}/std`, "--allow", "console"], { cwd: dirname(path), timeout: RUN_TIMEOUT });
    row.native = { exit: nat.code, stdout: nat.out, stderr: clip(nat.err, 500) };
    const wasm = await sh("node", [join(here, "wasm-run.mjs"), rmod], { cwd: dirname(path), timeout: RUN_TIMEOUT });
    row.wasm = { exit: wasm.code, stdout: wasm.out, stderr: clip(wasm.err, 500) };
  }

  const ok = c => c === 0;
  if (!ok(row.tsc.exit)) row.verdict = "invalid-probe";
  else if (!ok(row.compiler.exit)) row.verdict = row.compiler.internal ? "crash" : "refused";
  else if (row.native.stdout !== row.wasm.stdout || ok(row.native.exit) !== ok(row.wasm.exit)) row.verdict = "native-wasm-mismatch";
  else if (row.native.stdout === row.node.stdout && ok(row.native.exit) === ok(row.node.exit)) row.verdict = "equivalent";
  else if (!ok(row.native.exit) && ok(row.node.exit)) row.verdict = "crash"; // VM trap where Node succeeds
  else row.verdict = "diverges";
  process.stderr.write(`${row.verdict.padEnd(22)} ${rel}\n`);
  return row;
}

const rows = new Array(jobs.length);
let next = 0;
await Promise.all(Array.from({ length: JOBS }, async () => { while (next < jobs.length) { const i = next++; rows[i] = await probe(jobs[i]); } }));
if (!filter) writeFileSync(join(here, "results.jsonl"), rows.map(r => JSON.stringify(r)).join("\n") + "\n");
else for (const r of rows) console.log(JSON.stringify(r, null, 1));
