// Runs the generated programs beside the HIL and VM tests, then the front-end suite, and prints one table of Pass and Fail.
// Every test runs, also one that already passed on the same inputs, so that the table has the whole counts.
import { spawn } from "node:child_process";
import { createWriteStream, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const { values: given } = parseArgs({ options: {
  cores: { type: "string" }, count: { type: "string" }, "compiler-options": { type: "string", default: "" }, out: { type: "string" },
} });
const compiler = fileURLToPath(new URL("../../components/caldril-compiler/", import.meta.url));
const bin = fileURLToPath(new URL("../../bin/", import.meta.url));
const cores = Number(given.cores), out = given.out ? resolve(given.out) : mkdtempSync(join(tmpdir(), "caldril-full-test-"));
mkdirSync(out, { recursive: true });
const test = name => join(compiler, "tests", name, "bin/Release/net10.0", name) + (process.platform === "win32" ? ".exe" : "");
const needed = [test("Caldril.Hil.Combine"), test("Caldril.Hil.Tests"), test("Caldril.TypeScript.Frontend.Tests"), join(bin, "std/Caldril.TypeScript.Runtime.rhil")];
for (const path of needed) if (!existsSync(path)) { console.error(`${path} is not built. Run full.test without --no-build.`); process.exit(2); }

const started = Date.now(), minutes = () => ((Date.now() - started) / 60000).toFixed(1);
/** Runs a command with its output in a log. Its failures are read from what it writes, so the exit code alone is no answer. */
const run = (log, command, args, env = {}) => new Promise((done, failed) => {
  const file = createWriteStream(join(out, log)), child = spawn(command, args, { cwd: compiler, env: { ...process.env, RILL_HEAVY_LOCK: "held", ...env } });
  child.stdout.pipe(file, { end: false }); child.stderr.pipe(file, { end: false });
  child.on("error", failed).on("close", code => { file.end(); done(code); });
});
const rows = {}, failures = [], broken = [];

async function programs() {
  const counts = join(out, "counts.json");
  rmSync(counts, { force: true });
  const code = await run("programs.log", process.execPath, ["tests/node-programs/run.mjs", "--bin", bin, "--out", out, "--at-once", String(cores), ...(given.count ? ["--count", given.count] : ["--all"]), `--compiler-options=${given["compiler-options"]}`]);
  if (!existsSync(counts)) { broken.push(`The programs ended with ${code} and no result: programs.log`); return; }
  const { Programs, Pass, Fail, failed } = JSON.parse(readFileSync(counts, "utf8"));
  rows["Programs"] = { Total: Programs, Pass, Fail, Skipped: 0 };
  failures.push(...failed.map(a => `program ${a.id}: ${a.reason.split("\n")[0]}`));
  console.log(`Programs: done after ${minutes()} minutes`);
}

async function suite(title, name, threads) {
  const log = `${name}.log`, report = join(out, `${name}.json`);
  rmSync(report, { force: true });
  const code = await run(log, test(name), ["-noColor", "-ctrf", report], { RILL_TEST_THREADS: String(threads), RILL_TEST_FORCE: "1" });
  if (!existsSync(report)) { broken.push(`${title} ended with ${code} and no result: ${log}`); return; }
  const { summary, tests } = JSON.parse(readFileSync(report, "utf8")).results;
  rows[title] = { Total: summary.tests, Pass: summary.passed, Fail: summary.failed, Skipped: summary.skipped + summary.pending };
  failures.push(...tests.filter(t => t.status === "failed").map(t => `test ${t.name}: ${(t.message ?? "").split("\n")[0]}`));
  if (code !== 0 && summary.failed === 0) broken.push(`${title} ended with ${code}, though no test failed: ${log}`);
  console.log(`${title}: done after ${minutes()} minutes`);
}

await Promise.all([programs(), suite("HIL and VM tests", "Caldril.Hil.Tests", Math.ceil(cores / 4))]);
await suite("Front-end suite", "Caldril.TypeScript.Frontend.Tests", cores);

console.table(rows);
writeFileSync(join(out, "failures.txt"), failures.map(line => line + "\n").join(""));
for (const line of failures.slice(0, 20)) console.log(line.slice(0, 200));
if (failures.length > 0) console.log(`All ${failures.length} failures: ${join(out, "failures.txt")}`);
for (const line of broken) console.error(line);
console.log(`${minutes()} minutes. Logs and answers: ${out}`);
process.exitCode = failures.length > 0 || broken.length > 0 ? 1 : 0;
