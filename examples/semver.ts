// caldril-compile compile examples/semver.ts --level 4
// caldril-run examples/semver.rmod --allow "console:read,write" --allow "fs:read,write"
import { prompt } from "caldril:console";
import * as Fs from "caldril:fs";

interface Version {
  major: number;
  minor: number;
  patch: number;
}

interface Dependency {
  target: App;
  range: string;
  min: Version;
  limit: Version | undefined;
}

interface App {
  name: string;
  version: Version;
  deps: Dependency[];
}

function parseVersion(text: string): Version | undefined {
  const parts = text.split(".");
  if (parts.length !== 3) return undefined;
  for (const part of parts) {
    if (!/^(0|[1-9][0-9]{0,8})$/.test(part)) return undefined;
  }
  return { major: Number(parts[0]), minor: Number(parts[1]), patch: Number(parts[2]) };
}

function show(v: Version): string {
  return v.major + "." + v.minor + "." + v.patch;
}

function bump(v: Version, kind: string): Version {
  if (kind === "major") return { major: v.major + 1, minor: 0, patch: 0 };
  if (kind === "minor") return { major: v.major, minor: v.minor + 1, patch: 0 };
  return { major: v.major, minor: v.minor, patch: v.patch + 1 };
}

function compare(a: Version, b: Version): number {
  if (a.major !== b.major) return a.major - b.major;
  if (a.minor !== b.minor) return a.minor - b.minor;
  return a.patch - b.patch;
}

// Normalize a stable range to an inclusive minimum and an exclusive limit.
// A caret keeps the first nonzero component fixed, so ^0.3.1 stops at
// 0.4.0 and ^0.0.1 stops at 0.0.2.
function dependency(target: App, range: string): Dependency | undefined {
  if (range === "*") {
    return { target, range, min: { major: 0, minor: 0, patch: 0 }, limit: undefined };
  }
  const caret = range.startsWith("^");
  const tilde = range.startsWith("~");
  const open = range.startsWith(">=");
  const prefix = open ? 2 : (caret || tilde || range.startsWith("=") ? 1 : 0);
  const min = parseVersion(range.slice(prefix));
  if (min === undefined) return undefined;
  let limit: Version | undefined = undefined;
  if (caret && min.major > 0) limit = bump(min, "major");
  else if (tilde || (caret && min.minor > 0)) limit = bump(min, "minor");
  else if (!open) limit = bump(min, "patch");
  return { target, range, min, limit };
}

function accepts(d: Dependency, v: Version): boolean {
  const limit = d.limit;
  return compare(v, d.min) >= 0 && (limit === undefined || compare(v, limit) < 0);
}

function explain(d: Dependency): string {
  const limit = d.limit;
  if (d.range === "*") return "any version";
  if (limit === undefined) return "at least " + show(d.min);
  if (compare(limit, bump(d.min, "patch")) === 0) return "exactly " + show(d.min);
  return ">= " + show(d.min) + " and < " + show(limit);
}

const fileName = "semver.json";
const sample = `[
  { "name": "core", "version": "1.4.2", "dependencies": [] },
  { "name": "auth", "version": "0.3.1", "dependencies": [] },
  { "name": "api", "version": "2.1.0", "dependencies": [
    { "target": "core", "range": "^1.3.0" },
    { "target": "auth", "range": "^0.3.0" }
  ] },
  { "name": "worker", "version": "1.0.5", "dependencies": [{ "target": "core", "range": "~1.4.0" }] },
  { "name": "audit", "version": "1.2.0", "dependencies": [{ "target": "core", "range": "1.4.2" }] },
  { "name": "shop", "version": "3.0.0", "dependencies": [{ "target": "api", "range": "^2.0.0" }] },
  { "name": "reports", "version": "1.0.0", "dependencies": [{ "target": "worker", "range": "^1.0.0" }] }
]`;

function validName(name: string): boolean {
  return /^[a-z][a-z0-9_-]{0,15}$/.test(name);
}

function readDependency(value: unknown, a: App, byName: Map<string, App>): Dependency {
  if (value === null || typeof value !== "object" || !("target" in value) ||
      !("range" in value) || typeof value.target !== "string" || typeof value.range !== "string") {
    throw new Error("Expected a target and range for " + a.name);
  }
  const target = byName.get(value.target);
  const edge = a.name + " -> " + value.target;
  if (target === undefined || target === a || a.deps.some(d => d.target === target)) {
    throw new Error("Unknown, self or duplicate dependency: " + edge);
  }
  const d = dependency(target, value.range);
  if (d === undefined) throw new Error("Invalid range for " + edge);
  return d;
}

// Resolve names after creating every app so forward references and cycles work.
function decode(text: string): App[] {
  const data: unknown = JSON.parse(text);
  if (!Array.isArray(data)) throw new Error("Expected a list of apps.");
  const apps: App[] = [];
  const byName = new Map<string, App>();
  const pending: { app: App; deps: readonly unknown[] }[] = [];
  for (const item of data) {
    const row: unknown = item;
    if (row === null || typeof row !== "object" || !("name" in row) ||
        !("version" in row) || !("dependencies" in row) || typeof row.name !== "string" ||
        typeof row.version !== "string" || !Array.isArray(row.dependencies)) {
      throw new Error("Each app needs a name, version and dependency list.");
    }
    const name = row.name;
    if (!validName(name) || byName.has(name)) throw new Error("Invalid or duplicate app: " + name);
    const version = parseVersion(row.version);
    if (version === undefined) throw new Error("Invalid version for " + name);
    const app: App = { name, version, deps: [] };
    apps.push(app);
    byName.set(name, app);
    pending.push({ app, deps: row.dependencies });
  }
  for (const entry of pending) {
    for (const value of entry.deps) entry.app.deps.push(readDependency(value, entry.app, byName));
  }
  return apps;
}

// Only persist inputs. Bounds and blocked paths are derived on each run.
function encode(apps: App[]): string {
  const rows = apps.map(a => ({
    name: a.name,
    version: show(a.version),
    dependencies: a.deps.map(d => ({ target: d.target.name, range: d.range }))
  }));
  return JSON.stringify(rows, null, 2) + "\n";
}

let savedText = "";

function load(initialize: boolean): App[] {
  let text: string;
  try {
    text = Fs.readAllText(fileName);
  } catch (error) {
    // File open failure also covers unreadable files. Append creates a missing
    // file without truncating anything. Read it back before initializing it.
    if (!initialize || !(error instanceof Error) || error.cause !== 1) throw error;
    Fs.open(fileName, "append").close();
    text = Fs.readAllText(fileName);
    if (text === "") {
      const apps = decode(sample);
      save(apps);
      return apps;
    }
  }
  const apps = decode(text);
  savedText = text;
  return apps;
}

function save(apps: App[]): void {
  const text = encode(apps);
  if (Fs.readAllText(fileName) !== savedText) {
    throw new Error(fileName + " changed on disk. Type reload to read it.");
  }
  Fs.writeAllText(fileName, text);
  savedText = text;
}

// One installed version per app. Start at rejected edges and follow reverse
// dependencies. Each app gets one explanation, even with cycles or shared paths.
function blockedPaths(apps: App[]): Map<string, string> {
  const paths = new Map<string, string>();
  for (const a of apps) {
    for (const d of a.deps) {
      if (!accepts(d, d.target.version)) {
        paths.set(a.name, a.name + " -> " + d.target.name + " " + d.range);
        break;
      }
    }
  }
  let changed = true;
  while (changed) {
    changed = false;
    for (const a of apps) {
      if (paths.has(a.name)) continue;
      for (const d of a.deps) {
        const cause = paths.get(d.target.name);
        if (cause !== undefined) {
          paths.set(a.name, a.name + " -> " + cause);
          changed = true;
          break;
        }
      }
    }
  }
  return paths;
}

function list(apps: App[], reloaded = false): void {
  const paths = blockedPaths(apps);
  console.log("  APP              VERSION     STATE     DEPENDENCIES");
  for (const a of apps) {
    const deps: string[] = [];
    for (const d of a.deps) {
      const problem = accepts(d, d.target.version) ? "" : " (has " + show(d.target.version) + ")";
      deps.push(d.target.name + " " + d.range + problem);
    }
    const state = paths.has(a.name) ? "BLOCKED" : "OK";
    console.log("  " + a.name.padEnd(17) + show(a.version).padEnd(11) + " " + state.padEnd(10) +
      (deps.length === 0 ? "-" : deps.join(", ")));
  }
  const source = reloaded ? "Reloaded " + fileName + "  /  " : "";
  console.log("  " + source + apps.length + " apps  /  " + paths.size + " blocked");
}

function release(apps: App[], target: App, kind: string, preview: boolean): void {
  const old = target.version;
  const next = bump(old, kind);
  if (next.major > 999999999 || next.minor > 999999999 || next.patch > 999999999) {
    console.log("Version components are limited to nine digits.");
    return;
  }
  const before = blockedPaths(apps);
  target.version = next;
  const after = blockedPaths(apps);
  if (preview) target.version = old;
  else save(apps);

  console.log((preview ? "PREVIEW  " : "UPDATED  ") + target.name + "  " + show(old) + " -> " + show(next));
  let direct = 0;
  let rejected = 0;
  let example = "";
  for (const a of apps) {
    for (const d of a.deps) {
      if (d.target !== target) continue;
      direct++;
      const was = accepts(d, old);
      const now = accepts(d, next);
      if (!now) {
        rejected++;
        if (example === "") example = "dep " + a.name + " " + target.name + " ^" + show(next);
      }
      const status = now ? (was ? "ACCEPTS" : "NOW FITS") : (was ? "REJECTS" : "STILL OUT");
      console.log("  " + status.padEnd(12) + a.name.padEnd(17) + d.range.padEnd(11) + " " + explain(d));
    }
  }
  if (direct === 0) console.log("  No apps depend on " + target.name + ".");
  let blocked = 0;
  let restored = 0;
  for (const a of apps) {
    const path = after.get(a.name);
    if (path !== undefined && !before.has(a.name)) {
      console.log("  BLOCKED     " + path);
      blocked++;
    } else if (path === undefined && before.has(a.name)) {
      console.log("  RESTORED    " + a.name);
      restored++;
    }
  }
  const summary = direct === 0 ? "" : rejected + "/" + direct + " out of range  |  ";
  console.log("  " + summary + blocked + " newly blocked  |  " +
    restored + " restored  |  " + after.size + " blocked total");
  if (preview) console.log("  Unchanged. Apply with: bump " + target.name + " " + kind);
  else if (example !== "") console.log("  After checking compatibility, try: " + example);
}

function help(): void {
  console.log("  list                           Show versions, ranges and health");
  console.log("  preview APP major|minor|patch  Inspect a release without changing it");
  console.log("  bump APP major|minor|patch     Apply a release and report its impact");
  console.log("  add APP VERSION                Create an app, e.g. add web 1.0.0");
  console.log("  dep APP TARGET RANGE           Add or replace a range, e.g. dep web api ^2.0.0");
  console.log("  undep APP TARGET               Drop a dependency");
  console.log("  remove APP                     Delete an app with no dependents");
  console.log("  reload                         Read semver.json again");
  console.log("  reset yes                      Replace saved apps with sample data");
  console.log("  help | quit                    Show help or exit");
  console.log("  Stable X.Y.Z only. Use 1.2.3 or =1.2.3 for exact, ~1.2.3 for patches,");
  console.log("  ^1.2.3 for minor and patch, >=1.2.3 for a minimum, * for any version.");
  console.log("  ^0.3.1 allows patches only. ^0.0.1 is exact.");
}

function edit(apps: App[], words: string[]): void {
  const command = words[0];
  const name = words.at(1);
  if (name === undefined) {
    console.log("Type help for commands and arguments.");
    return;
  }
  const a = apps.find(item => item.name === name);
  if (command === "add" && words.length === 3) {
    const version = parseVersion(words[2]);
    if (a !== undefined) console.log("App already exists: " + name);
    else if (!validName(name)) console.log("Use 1-16 letters, digits, - or _, starting with a letter.");
    else if (version === undefined) console.log("Use a stable version like 1.2.3.");
    else {
      apps.push({ name, version, deps: [] });
      save(apps);
      list(apps);
    }
    return;
  }
  if (a === undefined) {
    console.log("Unknown app. Type list to see names or help for commands.");
    return;
  }
  if ((command === "preview" || command === "bump") && words.length === 3) {
    const kind = words[2];
    if (kind === "major" || kind === "minor" || kind === "patch") {
      release(apps, a, kind, command === "preview");
    } else console.log("Choose major, minor or patch.");
    return;
  }
  if (command === "remove" && words.length === 2) {
    for (const other of apps) {
      if (other.deps.some(d => d.target === a)) {
        console.log("Still in use. First run: undep " + other.name + " " + a.name);
        return;
      }
    }
    apps.splice(apps.indexOf(a), 1);
  } else if ((command === "dep" && words.length === 4) || (command === "undep" && words.length === 3)) {
    const target = apps.find(item => item.name === words[2]);
    if (target === undefined || target === a) {
      console.log("Choose a different existing app as the target.");
      return;
    }
    const index = a.deps.findIndex(d => d.target === target);
    if (command === "undep") {
      if (index < 0) {
        console.log("No such dependency.");
        return;
      }
      a.deps.splice(index, 1);
    } else {
      const d = dependency(target, words.at(3) ?? "");
      if (d === undefined) {
        console.log("Invalid range. Try ^1.2.3, ~1.2.3, 1.2.3, >=1.2.3 or *.");
        return;
      }
      if (index < 0) a.deps.push(d);
      else a.deps.splice(index, 1, d);
    }
  } else {
    console.log("Type help for commands and arguments.");
    return;
  }
  save(apps);
  list(apps);
}

function main(): void {
  let apps: App[];
  try {
    apps = load(true);
  } catch (error) {
    console.log("Cannot load " + fileName + ". " + (error instanceof Error ? error.message : "File error."));
    console.log('Check the JSON and launch with --allow "fs:read,write".');
    return;
  }
  console.log("CALDRIL  /  SemVer lab     Changes save automatically to " + fileName);
  list(apps);
  console.log("  Try: preview core minor  |  bump core major  |  reload  |  help  |  quit");
  while (true) {
    const line = prompt("\nsemver> ");
    if (line === undefined) break;
    const words = line.trim().toLowerCase().split(" ").filter(word => word !== "");
    if (words.length === 0) continue;
    const command = words[0];
    if (command === "quit" || command === "exit") break;
    try {
      if (command === "help" || command === "?") help();
      else if (command === "list") list(apps);
      else if (command === "reload" && words.length === 1) {
        apps = load(false);
        list(apps, true);
      } else if (command === "reset") {
        if (words.length !== 2 || words[1] !== "yes") {
          console.log("Type reset yes to replace your saved apps with sample data.");
          continue;
        }
        apps = decode(sample);
        save(apps);
        list(apps);
      } else edit(apps, words);
    } catch (error) {
      apps = decode(savedText);
      const message = command === "reload" ? "Reload failed. " : "Change not saved. ";
      console.log(message + (error instanceof Error ? error.message : "File error."));
    }
  }
}

main();
