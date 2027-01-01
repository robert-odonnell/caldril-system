# Moving a consumer from the install line to main

This guide covers the move from the install line's toolchain to main. It explains what to change in
TypeScript programs and in hosts, how to find each place, what `caldril-compile fix` does for you, and in which order to work.

**The install line** is the toolchain from before the Caldril language was removed: the branch `consumers`, last installed as
`d01c2cb9`. **Main** is caldril-system's `main`, and every toolchain installed from it, so once one is installed,
`install/current` is main. The steps below that say "on the install line" then need the old toolchain by its own directory,
`install/d01c2cb96d5f2d7df21dbf5e9028e8dd77310b10`. If your build follows `install/current`, point it at that directory
first, and move it back in step 4. `hostAbiVersion` in `sdk/caldril-sdk.json` tells the two apart: 4.3 or 5.0.

| | Install line, as checked | Main, as checked |
|---|---|---|
| caldril-compiler | `017cfb55` | `432793fb` |
| caldril-vm | `14c6c042` | `29aeaf26` |
| caldril-contracts | `49f77a57` | `2cd5da64` |
| Type rules | 2 | 3 |
| Host ABI | 4.3 | 5.0 |

The install line is the install `d01c2cb9` itself. That main is caldril-system `269baa38`, with version 0.2.0 of the browser
compiler.

## The short version

1. **Almost all the work can be done before the switch, on the install line.** Nearly every "after" program below compiles with
   both compilers and gives the same answer. Do that work first, in ordinary commits, while today's tests still run.
2. **The switch itself is all or nothing.** Compiler, VM, `Caldril.Hosting`, `Caldril.TypeScript.Runtime.rmod` and every `.rmod`
   change in one step. Modules of the two sides do not mix: the other side
   [refuses them](#21-every-module-must-be-rebuilt), so delete them all.
3. **A few programs compile on both sides and give another answer.** No diagnostic finds them and `caldril-compile fix` does not
   see them. [Section 1.1](#11-same-program-another-answer) shows the kinds, and the checker described there lists the
   places in your programs. Start with it.

## 1. TypeScript programs

In each example, `install:` and `main:` give what that side prints, or that it refuses the program.

### 1.1 Same program, another answer

The install line has one absent value: `null` and `undefined` are the same thing at run time. Main has two, as
JavaScript does. Where the install line could see that a program depended on the difference, it refused the
program. It could not see it in **generic code**, between two `unknown` values, or in text. Those programs compile on
both sides.

**A generic function that tests for `undefined`, called with a type that has `null`.**

```ts
function orElse<T>(value: T | undefined, other: T): T { return value === undefined ? other : value; }
console.log(orElse<number | null>(null, 7));
// install: 7
// main: null
```

If `null` should count as absent, say so. This gives the same answer on both sides:

```ts
function orElse<T>(value: T | undefined, other: T): T { return value ?? other; }
console.log(orElse<number | null>(null, 7));
// install: 7
// main: 7
```

A cache is the common case. On the install line a stored `null` looked like a missing entry, and was computed again:

```ts
class Cache<V> {
    private value: V | undefined;
    get(make: () => V): V { if (this.value === undefined) this.value = make(); return this.value; }
}
let made = 0;
const cache = new Cache<number | null>();
cache.get(() => { made++; return null; });
cache.get(() => { made++; return null; });
console.log(made);
// install: 2
// main: 1
```

**Two values compared in generic code, or as `unknown`.** `includes`, `indexOf` and `switch` follow the same rule, and so
do the keys of a `Map` or `Set`, with `has`, `delete`, `union` and the other set methods.

```ts
function same(a: unknown, b: unknown): boolean { return a === b; }
console.log(same(null, undefined));
// install: true
// main: false
```

```ts
function distinct<T>(values: readonly T[]): number { return new Set(values).size; }
console.log(distinct<number | null | undefined>([null, undefined, 1]));
// install: 2
// main: 3
```

**A default in generic code.** A default stands for `undefined` only.

```ts
function pick<T>(value: T | undefined, other: T): T { const { v = other } = { v: value }; return v; }
console.log(pick<number | null>(null, 7));
// install: 7
// main: null
```

**The text of a value that may be either.** The install line wrote `undefined` for both. If the type has only one of
the two, the text is the same on both sides.

```ts
function show(x: string | null | undefined): string { return `v=${x}`; }
console.log(show(null), show(undefined));
// install: v=undefined v=undefined
// main: v=null v=undefined
```

```ts
const names = new Map<string, string | null>([["a", null]]);
console.log(`${names.get("a")}`, `${names.get("z")}`);
// install: undefined undefined
// main: null undefined
```

**`typeof` kept as text.** The install line refused a comparison that could go wrong, but not the text itself.

```ts
function kind(value: unknown): string { return typeof value; }
console.log(kind(null), kind(undefined));
// install: undefined undefined
// main: object undefined
```

**Negative zero as text.** It prints `0`, as in JavaScript. This also changes a dictionary key made from a number.
`JSON.stringify` already wrote `0`, and `(-0.4).toFixed(0)` is still `-0`.

```ts
console.log(-0, `${-0}`, Math.round(-0.4));
// install: -0 -0 -0
// main: 0 0 0
```

**The order of a set intersection.** It follows the smaller set.

```ts
console.log([...new Set([1, 2, 3]).intersection(new Set([3, 2]))].join());
// install: 2,3
// main: 3,2
```

**A library imported only for its effects.** Its top-level code did not run on the install line, and it runs on main.
Look at each `import "Lib/file.ts";` that names nothing. If a host loaded that library itself to make it run, it can
stop after the switch, but it does no harm. A provider list that was empty for this reason is now filled
([2.5](#25-extensions-custom-sections-and-generators)).

```typescript
// Loud/loud.ts:  console.log("loud");
import "Loud/loud.ts";
console.log("app");
// install: app
// main: loud, then app
```

**A variable read by its own initializer.** It gave `0`, `false` or nothing, and stops the program now. Declare it first,
and give it the value that you mean.

```ts
function hold(f: () => number): number { return f(); }
const x: number = hold(() => x);
console.log(x);
// install: 0
// main: traps, 'x' is read before its declaration has run
```

**A limit of -1 for `runIsolated`.** As `heapBytes` or `units` it meant no limit. It throws a `RangeError` now. Leave the
limit out.

**The order of whole-number keys in JSON text.** `JSON.stringify` wrote keys that are whole numbers first, in ascending
order. Now it writes every key in the order it was added, as `Object.keys` does. An object without such keys gives the
same text.

```ts
const d: Record<string, number> = { b: 1, "10": 2, "2": 3 };
console.log(JSON.stringify(d));
// install: {"2":3,"10":2,"b":1}
// main: {"b":1,"10":2,"2":3}
```

This includes text that `JSON.parse` read and `JSON.stringify` writes again, and objects at any depth. Only code that
stores, hashes or compares the text is affected. To keep the old text for such keys, add them in ascending order, and
before the others.

**`Promise.all` when an input fails.** It waited for every input, and then threw the error of the first failed one in the
list. Now it throws as soon as one fails, with that one's error, as in JavaScript. The other inputs still run, so a
`catch` can start while they are at work.

```ts
const wait = (ms: number): Promise<void> => new Promise<void>(done => { setTimeout(() => { done(); }, ms); });
async function fail(name: string, ms: number): Promise<number> { await wait(ms); throw new Error(name); }
try { await Promise.all([fail("slow", 30), fail("quick", 5)]); } catch (e) { if (e instanceof Error) console.log(e.message); }
// install: slow
// main: quick
```

If the `catch` cleans up what the inputs use, wait for all of them first. This gives the same answer on both sides:

```ts
const wait = (ms: number): Promise<void> => new Promise<void>(done => { setTimeout(() => { done(); }, ms); });
let log = "";
async function work(name: string, ms: number, ok: boolean): Promise<number> { await wait(ms); log += name; if (!ok) throw new Error(name); return ms; }
const results = await Promise.allSettled([work("a", 30, true), work("b", 5, false)]);
console.log(log, results.map(one => one.status).join());
// install: ba fulfilled,rejected
// main: ba fulfilled,rejected
```

**The text of some library errors.** It now says what to write. This affects `toFixed`, `toPrecision`, `toExponential`,
a wrong array length and an invalid `Date`. The class is the same, so test that and not the message.

```ts
try { console.log((1).toFixed(200)); } catch (e) { if (e instanceof RangeError) console.log(e.message); }
// install: Invalid digits for toFixed
// main: Invalid digits for toFixed: use a whole number from 0 to 100.
```

**How to find them.** The checker finds the kinds that come from `null` and `undefined`, and each `JSON.stringify` whose
keys can be whole numbers. It does not see the others: a library imported for its effects, a variable read by its own
initializer, a limit of -1, `Promise.all`, and the text of errors. Search for those, all but the second:

```bash
rg -n '^import "|runIsolated|Promise\.all\(|\.message\b' -g '*.ts' .
```

Then use both of these:

- Check. `eng/upgrade-check` in caldril-compiler reads your projects with main's front end and lists each place, with the
  reason and the usual correction. **Give it all projects of the system in one call.** It then knows which types the
  programs give to a library's generic code, and leaves out what cannot happen. It reads the sources only, so
  nothing has to be built first, and package views are ignored.

  ```bash
  dotnet run --project eng/upgrade-check -c Release -- lib/Lib.rproj app/App.rproj
  ```

  ```
  Lib/or.ts:1:71: a test for one absent value
      export function orElse<T>(value: T | undefined, other: T): T { return value === undefined ? other : value; }
    'value' may be null, and this test for undefined was true for it: 'T' is 'number | null' at App/app.ts:2:13.
    If null should count too: value == null, or ?? for a default. For a Map entry, ask has().
  ```

  An error in a program hides places, and the report then ends with `NOT COMPLETE` and exit code 2. So do 1.2 and 2.4
  first. Four things need a word:
  - `--all` also lists generic code that no given project uses with `null` or `undefined`. Use it for a library that has
    users you did not give.
  - A number that becomes text is only counted, because no type says which can be `-0`. `--zero` lists them.
  - A `JSON.stringify` is listed when a dictionary or parsed JSON is in what it writes, because no type says which keys
    are whole numbers. It leaves out calls that write only objects with declared members.
  - It believes the types. It does not see a value that its type is wrong about, for example after `as`.

- Compare. Before the switch, record what the install line produces for your real inputs: printed text, stored
  JSON, documents and geometry. After it, compare. A lone `-0` that became `0` is expected.

As a wider check, 1,458 self-contained programs from the compiler's own tests were run on both sides. Of the 1,103 that
both compile, 1,050 did the same. In 20, text differed in a way that this section explains, 10 of them only in `-0`.
16 stop on both sides, with another message or another name in the stack. The last 17 stopped on the install line, by a
trap or when the module was loaded, and run now. Seven are newly refused, for the reasons in 1.2.

### 1.2 Newly refused

All of these are errors, so compiling finds every one. Each "after" also compiles on the install line.

`RILL0400` carries a TypeScript code and `RILL0350` is a rule of the profile.

**Not every path returns (`TS7030`).**

```ts
function sign(x: number): number | undefined { if (x > 0) { return 1; } }
console.log(sign(1));
// install: 1
// main: refused, TS7030
```

```ts
function sign(x: number): number | undefined { if (x > 0) { return 1; } return undefined; }
console.log(sign(1));
// install: 1
// main: 1
```

**A case that falls into the next (`TS7029`).** Empty cases may still share a body: `case 1: case 2: return "a";`.

```ts
function steps(n: number): string { let s = ""; switch (n) { case 1: s += "a"; case 2: s += "b"; } return s; }
console.log(steps(1));
// install: ab
// main: refused, TS7029
```

```ts
function steps(n: number): string { let s = ""; switch (n) { case 1: s += "ab"; break; case 2: s += "b"; break; } return s; }
console.log(steps(1));
// install: ab
// main: ab
```

**Code that is never reached (`TS7027`), and a label nobody uses (`TS7028`).** Delete them.

```ts
function one(): number { return 1; console.log("never"); }
console.log(one());
// install: 1
// main: refused, TS7027
```

**Reading `new Array<T>(n)` before it is written (`RILL0350`, "hold no value until they are written").** The install
line filled it with `0`, `false` or `""`. Loops that write every slot first are still accepted.

```ts
const totals = new Array<number>(3);
totals[1] += 4;
console.log(totals.join());
// install: 0,4,0
// main: refused, hold no value until they are written
```

```ts
const totals = new Array<number>(3).fill(0);
totals[1] += 4;
console.log(totals.join());
// install: 0,4,0
// main: 0,4,0
```

`fill` puts **one** object in every slot. For objects, make each its own:

```ts
const rows = Array.from({ length: 2 }, () => ({ n: 0 }));
rows[0].n = 1;
console.log(rows[1].n);
// install: 0
// main: 0
```

**A Map's `entries()` kept in a variable (`RILL0350`, "An iterator is not supported as a value yet").** The install
line made it an array.

```ts
const prices = new Map([["a", 1]]);
const all = prices.entries();
for (const [name, price] of all) console.log(name, price);
// install: a 1
// main: refused, An iterator is not supported as a value yet
```

```ts
const prices = new Map([["a", 1]]);
const all = [...prices.entries()];
for (const [name, price] of all) console.log(name, price);
// install: a 1
// main: a 1
```

**`instanceof` a generic class, then reading a member (`RILL0350`, "but not of what").** The test does not say which
type argument the object has. Name it: the annotation is tested when the program runs.

```ts
class Node<T> { constructor(readonly value: T) {} }
class Leaf<T> extends Node<T> { extra = 1; }
function sum(n: Node<number>): number { if (n instanceof Leaf) { return n.value + n.extra; } return 0; }
console.log(sum(new Leaf(3)));
// install: 4
// main: refused, but not of what
```

```ts
class Node<T> { constructor(readonly value: T) {} }
class Leaf<T> extends Node<T> { extra = 1; }
function sum(n: Node<number>): number {
    if (n instanceof Leaf) { const leaf: Leaf<number> = n; return leaf.value + leaf.extra; }
    return 0;
}
console.log(sum(new Leaf(3)));
// install: 4
// main: 4
```

**Changing a tuple of several types in place (`RILL0350`, "whose length or position types it could invalidate").** This
covers `reverse`, `push`, `pop` and the other methods that change an array, and a write at an index that is only a
`number`, which says "needs a statically known position type". A tuple of one type, such as `[number, number]`, may still be
changed, and so may one position: `pair[0] = 5`.

```ts
const pair: [number, string] = [1, "a"];
pair.reverse();
console.log(pair.length);
// install: 2
// main: refused, whose length or position types it could invalidate
```

```ts
const pair: [number, string] = [1, "a"];
const turned: [string, number] = [pair[1], pair[0]];
console.log(turned[0]);
// install: a
// main: a
```

**An overload that its implementation stores differently (`RILL0350`, "cannot run this overload").** An array of one type
does not fit an implementation that takes an array of another, even where TypeScript allows it. Some of these ran, and
others trapped. Give the implementation the overload's type.

```ts
interface Point { x: number }
interface Named { x: number; name: string }
function count(from: Named[]): number;
function count(from: string): number;
function count(from: string | Point[]): number { return from.length; }
console.log(count([{ x: 1, name: "a" }]), count("abc"));
// install: 1 3
// main: refused, cannot run this overload
```

```ts
interface Named { x: number; name: string }
function count(from: Named[]): number;
function count(from: string): number;
function count(from: string | Named[]): number { return from.length; }
console.log(count([{ x: 1, name: "a" }]), count("abc"));
// install: 1 3
// main: 1 3
```

**An override that is stored differently (`RILL0350`, "The compiler cannot yet override").** The case that compiled before is
a method with a rest parameter, overridden by one with single parameters. It was wrong there: the override got the
whole array as its first argument. Declare the override with the rest parameter.

```ts
class Log { write(...parts: unknown[]): number { return parts.length; } }
class Loud extends Log { override write(first: unknown): number { console.log(typeof first); return 1; } }
const log: Log = new Loud();
log.write(1);
// install: object
// main: refused, The compiler cannot yet override
```

**An overload chosen by a value that may have changed (`RILL0350`, "Test the value again just before the call").** It needs an
overload for `undefined` alone, and a variable that a closure assigns. Do what the message says.

**An `@intrinsic` declaration whose result may be absent (`RILL0350`, "must be declared with the signature").** The
absent result is `undefined`, where it was `null`. It affects `regex_match`, `bigint_from_f64`, `bigint_format`,
`bigint_unary`, `bigint_binary` and `bigint_narrow`. Find them with `rg -n -A3 '@intrinsic' -g '*.ts' .`. This is the one
program change that **cannot** be made early, since each side takes only its own spelling.

```ts
/** @intrinsic regex_match */
declare function match(pattern: string, flags: string, text: string, start: number, mode: number): number[] | null;
console.log(match("b", "", "abc", 0, 0) == null);
// install: false
// main: refused, must be declared with the signature
```

```ts
/** @intrinsic regex_match */
declare function match(pattern: string, flags: string, text: string, start: number, mode: number): number[] | undefined;
console.log(match("b", "", "abc", 0, 0) == null);
// install: refused, must be declared with the signature
// main: false
```

**Anything written in Caldril.** A TypeScript project can reference TypeScript libraries only. This covers `Std`, your
own Caldril modules and adapters, and package views. See [section 2.4](#24-caldril-modules-std-and-package-views).

Several other forms are refused with a better message, and were an internal error (`RILL0901`) or another refusal
before: `[].length`, a promise passed to generic code that makes a promise of it, and a generic value read by a string
key. A program that builds on the install line has none of these.

### 1.3 Newly accepted: workarounds that can go

None of this is needed for the switch. Do it afterwards, because the simpler form does **not** compile on the
install line, and going back would then be harder.

**Telling `null` from `undefined`.** Refused before with "cannot tell null from undefined". You may have written
`x == null`, `Object.hasOwn`, or a flag beside the value. `x == null`, `??` and `?.` still react to either.

```ts
function state(x: number | null | undefined): string { return x === undefined ? "missing" : x === null ? "cleared" : "set"; }
console.log(state(undefined), state(null), state(1));
// install: refused, cannot tell null from undefined
// main: missing cleared set
```

**A default where the type has `null`.** `null` stays `null`. A workaround of `= null` and `?? 5` turns both into 5, so
replace it only where that is what you want.

```ts
function size(x: number | null = 5): number | null { return x; }
console.log(size(null), size());
// install: refused, A default applies to undefined and not to null
// main: null 5
```

**An optional or absent member in JSON.** `undefined` is left out and `null` is written.

```ts
function body(id: number, note?: string | null): string { return JSON.stringify({ id, note }); }
console.log(body(1), body(1, null));
// install: refused, JSON.stringify needs a value whose keys are known here
// main: {"id":1} {"id":1,"note":null}
```

**A condition on an object, or on text that is never empty.**

```ts
interface Options { depth: number }
function depth(o?: Options): number { const used = o || { depth: 2 }; return used.depth; }
function mode(m?: "on" | "off"): string { return m ? m : "unset"; }
console.log(depth(), mode("on"), mode());
// install: refused, takes boolean operands
// main: 2 on unset
```

A `number`, `string` or `boolean` that may also be absent is still refused as a condition, and so is a plain
`number`. The message now gives both spellings, and `caldril-compile fix` writes them.

**A tested read of an array.** An untested read past the end still traps.

```ts
const rows: number[][] = [];
console.log((rows[0] || []).length, rows[3] === undefined);
// install: refused, takes boolean operands
// main: 0 true
```

**A written `any`.** It is tested where it enters a typed place, and a wrong value traps there. Reading a member of an
`any` is refused, and so is an `any` that nobody wrote (`TS7006`). Parsed JSON is not an object of your interface: it
traps where one is wanted. Where the test cannot be made at all, as for `("on" | "off")[]` inside an object, the
program is refused: "No test when the program runs can tell".

```ts
const parsed: any = JSON.parse("3");
const n: number = parsed;
console.log(n + 1);
// install: refused, 'any' is not in the profile
// main: 4
```

**Printing an `unknown`, an error, or an object with `toString()`.** A plain object or an array is still refused.

```ts
class Part { toString(): string { return "part 7"; } }
const u: unknown = 3;
console.log(new Part(), new Error("bad"), u);
// install: refused, console.log
// main: part 7 Error: bad 3
```

**Any iterable, not only arrays.** This holds for `Array.from`, `new Set`, `new Map`, `Promise.all`,
`Object.fromEntries` and `yield*`. `new Set(undefined)` gives an empty set, where the install line trapped.

```ts
function* ids() { yield 1; yield 2; }
console.log(new Set(ids()).size, Array.from(ids()).length, Object.keys(Object.fromEntries(new Map([["a", 1]]))).length);
// install: refused, Array.from on a source other than
// main: 2 2 1
```

**`Array.isArray` on an `unknown`.**

```ts
const data: unknown = [1, 2];
if (Array.isArray(data)) console.log(data.length);
// install: refused, Array.isArray on a type without
// main: 2
```

**Smaller ones.**

```ts
interface Holder { xs: number[] }
function big(h?: Holder): string | undefined { return h?.xs.filter(x => x > 1).join(); }
function upper<T extends string>(x: T): string { return x.toUpperCase(); }
async function kind(): Promise<{ k: "a" }> { return Promise.resolve({ k: "a" }); }
console.log(big({ xs: [1, 2] }), upper("a"), (await kind()).k, new Uint8Array([]).length);
// install: refused
// main: 2 A a 0
```

`import("./x.ts").T` works as a type too.

## 2. Hosts and builds

### 2.1 Every module must be rebuilt

The install line writes RMOD version 7 and main now writes version 10 (7 at `269baa38`). Each side reads only its own version:

| Mix | Result |
|---|---|
| Old library given to main's compiler | `RMOD version 7 is unsupported; expected version 10.` |
| Old module on main's VM | `unsupported module version` |

Main refuses every old module at load, however small. Delete the old modules all the same, so that none is left to be
found later.

Look for modules that a build does not make: checked-in `.rmod` files, test fixtures, modules in a database, a blob
store or a browser cache, and modules embedded in an application. If you compile user programs and keep the result,
keep the source as well and rebuild, or make the toolchain version part of the cache key.

A module that holds custom sections (25), extension provenance (26) or source entries (27) is refused by name.

### 2.2 Host ABI 5.0

| Removed in 5.0 | Instead |
|---|---|
| `rill_machine_open_inbox`, `_post`, `_withdraw`, `_close_inbox`, `rill_machine_request_peak`, `rill_reply_vtable`, `RILL_E_FULL` (9), feature `requests` | A native interface that hands the program its work, below |
| `rill_debug_local_field`, `rill_debug_local_field_count`, `rill_debug_local_field_name` | Nothing: no local holds a value with fields of its own. Read an object's fields through its handle |
| `rill_read_custom_sections` | Provisions ([2.5](#25-extensions-custom-sections-and-generators)), or `caldril-compile compile --metadata` |
| `compositionRefusal` in trap details and trap records | The trap's `message`, which names the class and the reason |
| Module problems `extension-provenance-invalid`, `source-entry-invalid`, `composition-refusal-invalid`, `custom-section-invalid` | `module-invalid`. The message names the section |

For a debugger, `store_id` of a value and `in_memory` of a local are now always 0: an isolate has one store, and every local is one cell.
Everything else that 4.3 had is unchanged, and 5.0 adds functions for debuggers (`rill_debug_…`). In C, check that `RILL_ABI_VERSION_MAJOR` is 5, and in CMake ask for
`find_package(CaldrilHost 5.0 …)`. To find uses:

```bash
rg -n 'open_inbox|machine_post|machine_withdraw|close_inbox|request_peak|reply_vtable|RILL_E_FULL|read_custom_sections|compositionRefusal|"requests"' .
```

A host still has **one** absent value: `null` and `undefined` both reach it as null. Coming back, an absent result is
the one that the declared type has: `null` for `string | null`, `undefined` for `string | undefined`. A native type
with both is refused on both sides ("the host has one absent value: keep one of them").

### 2.3 .NET: `Caldril.Hosting` 5.0.0

The package needs a 5.x library, and the old package refuses the new library: `caldril_host ABI 5.0 is incompatible with
Caldril.Hosting (requires major 4)`. The new package refuses the old library in the same way. Update both together.

A string that has half of a surrogate pair, as a Windows file name can, now fails the call: `NewString` throws a
`RillNativeException`, and a string field of a service an `ArgumentException`. Before, the program got another text.

The C# compiler finds every use of what went (`CS1061`, `CS0117`):

- `RillRuntime.SupportsRequests`
- `RillMachine.OpenInbox`, `Post` and `CloseInbox`
- `RillMachine.ReadCustomSections`
- `RillTrapDetails.CompositionRefusal` and `RillCompositionRefusal`

**Replacing the inbox.** The program asks for work through a native interface, and the host runs a machine for it from
a prepared program. Preparing happens once, and a machine per request keeps requests apart. This works on both
sides, so do it before the switch. Before:

```csharp
machine.OpenInbox(capacity: 16, maxOpen: 16);
Task<byte[]> reply = machine.Post(request);
machine.CloseInbox();
```

After, the program:

```ts
/** @namespace Shop */
/** @library shop.jobs
 * @grants run */
export interface Job {
    text(): string;
    done(reply: string): void;
}
/** @library shop.jobs
 * @grants run */
export declare const Job: { next(): Job | undefined; };

for (let job = Job.next(); job !== undefined; job = Job.next())
    job.done(job.text().toUpperCase());
// install: compiles
// main: compiles
```

And the host:

```csharp
var queue = new ConcurrentQueue<(string Text, TaskCompletionSource<string> Reply)>();
var open = new ConcurrentDictionary<ulong, (string Text, TaskCompletionSource<string> Reply)>();
var last = 0UL;
var jobs = new RillNativeLibrary("shop.jobs", 1, "run");
jobs.Interface("Job", requiredRights: 1)
    .Method("Job.next", call =>
    {
        if (!queue.TryDequeue(out var job)) { call.Return(RillValue.FromInt32(0)); return; }   // absent
        var id = Interlocked.Increment(ref last);
        open[id] = job;
        call.Return(call.NewHost(call.ResultType, id));
    })
    .Method("Job.text", call => call.Return(call.NewString(open[call.HostId(call.Argument(0))].Text)))
    .Method("Job.done", call =>
    {
        if (open.TryRemove(call.HostId(call.Argument(0)), out var job))
            job.Reply.SetResult(call.ReadString(call.Argument(1))!);
    });

using var program = RillProgram.Create();
program.LoadModuleFile("worker.rmod");
program.LoadModuleFile("Caldril.TypeScript.Runtime.rmod");
program.RegisterNatives(jobs);
program.Prepare();

async Task<string> Ask(string text)
{
    var reply = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
    queue.Enqueue((text, reply));
    using var machine = program.CreateMachine();
    machine.GrantNatives("shop.jobs", 1);
    var exit = machine.Run(RillRunLimits.Default, CancellationToken.None);
    if (exit.Status != RillExitStatus.Returned) throw new InvalidOperationException(exit.Report);
    return await reply.Task;
}
```

`Ask` runs the machine on the calling thread, and several threads may call it at once. A machine takes whichever job is
first, so one call's machine may answer another's. If a machine can trap in your case, also fail the replies of the
jobs it had taken: this example leaves them waiting. If one long-lived machine kept state between requests, that
state now has to live in the host.

### 2.4 Caldril modules, `Std` and package views

`caldril-compile` compiles TypeScript only. The Caldril language, its compiler and its library now have a repository of their own,
`robert-odonnell/caldril`. Each of these is refused:

| You have | Main says |
|---|---|
| `package-view:` in a `.rproj` | `Unknown project key or malformed line 'package-view: …'` |
| `--package-view M=file` | `Unknown option '--package-view'.` (exit 2) |
| A reference to a Caldril module | `RILL0600: The module 'X' is not a TypeScript library, so a TypeScript project cannot reference it` |
| `import … from "Std…"` | `TS2307: Cannot find module 'Std/…'` |
| A `.caldril` input | `The compiler input must use the .ts or .rproj extension.` (exit 2) |
| `language: caldril` | `RILL0111: … This compiler builds only TypeScript projects.` |
| `caldril-servicegen --caldril`, `--caldril-namespace` | `unknown argument --caldril` |

To find them:

```bash
rg -n 'package-view|language: caldril|\.caldril\b|Std\.rmod|Prelude\.rmod|no-stdlib|servicegen' .
rg -n "from [\"']Std" -g '*.ts' .
```

**A Caldril facade over host natives becomes a TypeScript library.** The install line compiles it too, so do this first.
Before, `ScopeFacade.caldril`, with a package view that maps `@example/scope-facade`:

```
namespace Example;
export native("benchmark.scopes", version = 1) interface IRequest {
  static fn operationId() -> string;
  static fn scopes() -> array<string>;
}
```

After, `facade.ts` in a project `ScopeFacade` with no `main:`:

```ts
/** @namespace Example */

/** @library benchmark.scopes */
export declare const IRequest: { operationId(): string; scopes(): readonly string[] };
// install: compiles
// main: compiles
```

Programs then write `import { IRequest } from "ScopeFacade/facade.ts"` and drop the package view. `@namespace` keeps
the type names that the host sees (`Example.IRequest`).

**A generated Caldril client of your own service becomes a TypeScript file that you write.** `caldril-servicegen` still makes
the C++ header and the .NET binding, but no client. The contract, the numbers and the bytes stay the same, so the host
does not change. caldril-vm has a complete one, with strings, records and lists:
`hosting/dotnet/examples/Greeter/program/greeter_service.ts`. The core of it:

```ts
/** @intrinsic service_request */
declare function send(grant: number, contractId: number, version: number, op: number, request: Uint8Array, deadlineMs: number): number | Uint8Array;

// Service 66, contract 123, version 1. Operation 1 takes an i32 and gives an i32. Integers are little-endian.
export function price(part: number): number {
    const request = new Uint8Array(4);
    new DataView(request.buffer).setInt32(0, part, true);
    const response = send(66, 123, 1, 1, request, 0);
    if (typeof response === "number") throw new Error(`price failed with ${response}`);   // the error's code
    return new DataView(response.buffer).getInt32(0, true);
}
// install: compiles
// main: compiles
```

**`Std`.** The usual parts are globals or come from the runtime library, which every program links. This path
is the same on both sides, and `caldril:args` is main's name for it:

```ts
import { count, get } from "Caldril.TypeScript.Runtime/args.ts";
console.log(count() > 9, get(9) === undefined, Math.max(1, 2));
// install: false true 2
// main: false true 2
```

Files are in `caldril:fs`, the console in `caldril:console`, and elapsed time in `caldril:clock`. Before `caldril:` these were
`Caldril.TypeScript.Runtime/fs.ts` and so on, which still work for now.

### 2.5 Extensions, custom sections and generators

Compiler extensions are gone, and with them `--extension`, `--emit-extension-source`, the `extensions` that a .NET or
browser host registered, and everything they wrote into a module. If you use one, this is likely your largest
change. What to use instead depends on what the extension did:

- **It listed the generators or parts in a module.** Use a provision token. The VM verifies the list, and the host
  reads it with `RillProgram.Providers(module, "contract.ts/Generators")`, which exists on both sides.
- **It described inputs.** Make them a readonly property of the class, and read them at run time.
- **It generated source.** Generate the `.ts` files in a build step before `caldril-compile`, and list them in the project.
- **It read tags or comments.** There is no replacement in the module. Read the source, or
  `caldril-compile compile --metadata`.

A provision, in three projects. All of it compiles on both sides:

```ts
// Contract/contract.ts
export interface Part { readonly name: string; }
export interface IGenerator { readonly inputs: readonly string[]; build(size?: number): Part; }
export const Generators: Provision<IGenerator> = Symbol("generators");
// install: compiles
// main: compiles
```

```typescript
// Plates/plate.ts
import { Generators, type IGenerator, type Part } from "Contract/contract.ts";
export class Plate implements IGenerator {
    readonly inputs = ["size"];
    build(size?: number): Part { return { name: `plate ${size ?? "standard"}` }; }
}
provide(Generators, Plate);

// App/app.ts
import { Generators } from "Contract/contract.ts";
import "Plates/plate.ts";
for (const one of providers(Generators)) console.log(one.key().typeName(), one.create().build(3).name);
// prints: plate.ts/Plate plate 3
```

Four rules catch people out. The first three are the same on both sides:

- The project that declares the interface must declare a token for it. A token only in another project is refused:
  `'Contract' declares no provision token for its interface 'G'`.
- The class must write `implements IGenerator`. A lookalike is refused.
- A token is named only in `provide` and `providers`. It is not a value.
- On the install line, the program does not pull in a library that it imports only for its effects. **The host must load
  `Plates.rmod` itself** (`LoadModuleFile`, `caldril-run --module`, or `moduleFiles` in the browser, since `references` is not
  enough). Otherwise the list is empty, with no error. On main the import is enough, once the module can be found.

**`compose` from a package view** (`__source_compose`, `__source_compose_keyed`) becomes a function of your own, with
the tag `@composes` naming the parameter that takes the generator. The checks and messages `RILL0350` and `RILL0351`
stay. The function does its own bookkeeping: reserving an id, returning the document that was already made, and
undoing an unfinished reservation. This compiles on both sides:

```ts
export interface IGenerator { readonly inputs: readonly string[]; generate(scale?: number): string; }
export const Generators: Provision<IGenerator> = Symbol("generators");
/** @composes generator */
export function compose(id: string, generator: IGenerator, scale?: number): string {
    return `${id}=${generator.generate(scale)}`;
}
class Plate implements IGenerator { readonly inputs = ["w"]; generate(scale = 1): string { return `plate ${scale}`; } }
console.log(compose("a", new Plate(), 3));
// install: a=plate 3
// main: a=plate 3
```

### 2.6 Command line

| Install line | Main |
|---|---|
| `--package-view`, `--extension`, `--emit-extension-source`, `--no-stdlib` | Remove them. Each is an unknown option (exit 2) |
| `--lang caldril` | Remove it. `ts` and `typescript` remain |
| `caldril-compile dump <stage>` | Gone. `caldril-compile compile --metadata` inspects sources |
| Exit code 3 ("unavailable") | Gone. The codes are 0, 1, 2 and 4 |
| `caldril-compile-ts` and `caldril-index-ts` | `caldril-compile` and `caldril-index` |
| `std/` holds `prelude.caldril`, `Prelude.rmod`, `Std.rmod` and `Caldril.TypeScript.Runtime.rmod` | Only `Caldril.TypeScript.Runtime.rmod`. Load no other |
| | `caldril-compile fix`, new ([section 3](#3-what-caldril-compile-fix-does)) |
| | `caldril-compile compile --level 2`, `3` or `4`, new; 4 when it is left out |

A script that must run both toolchains during the move passes `--no-stdlib` to the install line's `caldril-compile` only.

If you read `--diagnostics-out`: an entry can now have `rule`, and a fix `name` and `preservesMeaning`. `refusal` has a
third value, `limit`. `extension` is gone. `externalCode` now appears only on TypeScript's own errors. An import used
only for types was refused with `TS1484`, and is accepted now without `type`.

### 2.7 In the browser

Checked with a real build of each side in Chromium 159.

**Replace the whole bundle at once.** `caldril-vm.js`, `caldril-vm.wasm`, the scripts beside them, the compiler and `std/`
belong together. Scripts of one side with a VM of the other stop at the first run, with exit code 70:
`caldril-vm: requires caldril_host ABI major 5 (found 4.3)`. An old module in a browser cache is refused as in
[2.1](#21-every-module-must-be-rebuilt), also with exit code 70.

**The compiler** (`caldril-compiler.js`, package `@caldril/compiler-wasm`). The package is 0.2.0 from this change on, and was
0.1.0 before.

| Install line | Main |
|---|---|
| `compile(source)` without `language` compiled **Caldril** | It compiles TypeScript |
| `language: 'caldril'` | Throws `unknown language caldril; expected typescript` |
| `standardLibrary`, `packageView` in `compile`'s options | Throws `compile option 'packageView' was removed: …`, which says what to do instead. Any other unknown option throws too |
| `standardLibrary` in `loadRillCompiler`'s options | Throws in the same way |
| `compiler.dump(…)`, `compiler.readCustomSections(…)` | Gone. A call throws a `TypeError` |
| `extension` on a diagnostic | Gone |
| | `debug: true` in `compile`'s options, new: a module for a debugger, with its names in `debugNames` |
| | `compiler.run(['fix', 'main.ts', '--all'])`, new |
| | `compiler.prepareTypeScript()`, new and optional: does the first compile's preparation ahead of time |
| A .NET host that called `BrowserTool.RegisterExtensions` | Gone |

**The VM** (`caldril-runtime.js`). `run`, `loadRillRuntime` and `loadRillRuntimeInWorker` take what they took, and page
services, `providerToken`, `allow` and `onTrap` work as before. `compositionRefusal` is gone from `trapDetails` and from
trap records. Code that calls the module's C functions itself loses `rill_browser_set_inbox`, `_post`,
`_take_replies`, `_close_inbox` and `rill_browser_read_custom_sections`. In place of the inbox, let the program ask a
page service for its next piece of work.

**Files in `std/`.**

- `Caldril.TypeScript.Runtime.rmod` is needed by the compiler, and by each run. Hand it over, as before:

  ```js
  await runtime.run(module, {
      allow: 'console:write',
      references: { 'Caldril.TypeScript.Runtime.rmod': compiler.readBytes('/caldril/std/Caldril.TypeScript.Runtime.rmod') },
  });
  ```

- `prelude.caldril` and `Std.rdbg` are gone. The compiler no longer asks for `prelude.caldril`.

The `typescript.html` demo shows how to compile and run a program in the browser.

### 2.8 The compiler as .NET packages

Reference `Caldril.TypeScript.Frontend`; the rest follow at exact versions. The packages do not carry `std`: pass the `bin/std` of
the same build.

`Caldril.Compiler.Driver`, `Caldril.Compiler.Lowering`, `Caldril.Compiler.Semantics` and `Caldril.Compiler.Syntax` are gone, as packages
and as assemblies. The namespace `Caldril.Compiler.Driver` stays, so a `using` of it still compiles. A script that looks for
`Caldril.Compiler.Driver.dll` to see whether the compiler is there should look for `Caldril.TypeScript.Frontend.dll`.

The compiler is now three libraries, `Caldril.TypeScript.Frontend`, `Caldril.Backend` and `Caldril.Rmod.Assembler`, so three more
packages are gone. Their types keep their names and namespaces, so no `using` changes. Only the reference does, and one
to `Caldril.TypeScript.Frontend` brings the other two:

| Gone | Its types are in |
|---|---|
| `Caldril.Compiler.Core` | `Caldril.Rmod.Assembler` |
| `Caldril.Compiler.IO` | `Caldril.Rmod.Assembler` for writing module files (`RmodV6ArtifactWriter`, `ModuleDebugNames`), `Caldril.TypeScript.Frontend` for project manifests, compilation requests and options, and `ICompilerFileSystem` |
| `Caldril.TypeScript.Runtime` | `Caldril.TypeScript.Frontend` |

The module `std/Caldril.TypeScript.Runtime.rmod` is another thing and stays, with the same name.

To find all of these:

```bash
rg -n 'Caldril\.Compiler\.(Core|IO|Driver|Lowering|Semantics|Syntax)|TypeScript\.Runtime(\.dll|")' -g '*.csproj' -g '*.props' -g '*.json' -g '*.sh' -g '*.ps1' .
```

## 3. What `caldril-compile fix` does

`caldril-compile fix <input.ts|input.rproj>` lists repairs for the program's **errors**, each checked by compiling the changed
program. `--all` applies those marked "the fix": they keep the meaning, and only one does. `--dry-run` shows what
would be written. `--apply <id>` takes a repair that you choose. The install line does not have the command, but you can
run main's `caldril-compile` on your sources before the switch. Its references must then be libraries that main built.

| Repair | What it does | With `--all`? |
|---|---|---|
| `let` | `var` to `let` | Yes, where the scope allows it |
| `strict-equality` | `a == 1` to `a === 1` | Yes, where the types match |
| `truthy` | `if (s)` to `if (s !== undefined && s !== "")`, JavaScript's test | Yes |
| `presence`, `nullish` | `if (s !== undefined)`, or `n ?? 5` in place of `n \|\| 5` | No. It may change the result, so choose it |
| `insert-new` | `Error("x")` to `new Error("x")` | Yes for `Error(…)`, no for `Map(…)` |
| `substr-slice` | `substr` to `slice` | Yes, where start and length are written as numbers |
| `delete-import`, `type-import`, `side-effect-import` | For an import that nothing uses: removes it, makes it `import type`, or keeps only its effects | No. Choose one: the first two also stop your own file from being initialized |
| `code-points`, `copy`, `remove-extends` | `charCodeAt` to `codePointAt`; copies an array; removes `extends null` | No |

**Expect little from it here.** Most of these errors exist on the install line too, so a program that builds there has
none of them. For the changes in this document:

| Change | `caldril-compile fix` |
|---|---|
| Another answer, no error (1.1) | Sees nothing: "The program has no errors." |
| `TS7030`, `TS7029`, `TS7027`, `TS7028` | No repair |
| `new Array<T>(n)`, Map iterators, `instanceof`, tuples, overloads, overrides, `@intrinsic` | No repair. The message says what to write |
| Hosts, `.rproj` keys, options | Not its job |

Its use is after the switch, for new code and for code brought from elsewhere.

## 4. The order

**Step 1. Record what you have, on the install line.** Keep the output of your tests and of your real programs, and
the installed toolchain itself. From here on use it by its own directory, not as `install/current`.
*Check:* two recordings of the same run are equal. If not, find out why first.

**Step 2. Make the changes that work on both sides, still on the install line.** In this order, each its own commit:

1. Caldril facades and package views to TypeScript libraries (2.4).
2. `compose`, extensions and custom sections (2.5).
3. The inbox (2.3).
4. The refused program forms (1.2), except `@intrinsic`.
5. The silent ones (1.1). Run `eng/upgrade-check` over all projects, correct or accept each place, and keep the last
   report. It is complete only when the four above are done.

*Check after each:* your tests pass on the install line, and the output equals step 1's. This is the reason to do
it here: a difference can only come from your own change.

**Step 3. Compile with main's toolchain, without switching to it.** Write the modules to another directory. Start with the
libraries that depend on nothing, then go up, because a library that fails hides the errors of everything above it.
Use `caldril-compile fix <project> --all --dry-run` to see what it offers.
Correct the `@intrinsic` signatures here in a branch, for step 4.
*Check:* every project compiles, `eng/upgrade-check` no longer says `NOT COMPLETE`, and the searches of 2.4 find nothing but the `--no-stdlib` that step 4 removes.

**Step 4. Switch, in one commit:** `caldril-compile`, `Caldril.TypeScript.Runtime.rmod`, the VM library, `Caldril.Hosting` 5.0.0, the browser
files, the `@intrinsic` signatures and the options that went. Delete every old `.rmod` and build them all again.
*Check, in this order:*

1. `caldril-compile --help` lists `fix` and does not list `dump`.
2. The host starts, so the ABI matches.
3. No message says `unsupported module version` or `ImportDigestMismatch`. If one does, a stale module is left
   ([2.1](#21-every-module-must-be-rebuilt)). A module that no test loads gives no message, so also check that every `.rmod`
   is newer than the switch.
4. For every token, `Providers(…)` gives as many as before.
5. Your tests pass.
6. The output equals step 1's, apart from what section 1.1 explains.
7. In the browser, a page compiles and runs one program.

**Step 5. Deploy the host and the modules together.** Clear or rebuild stored modules in the same release. To go back,
put back **both** the old host and the old modules.
*Check:* load one stored module of each kind before you open the release to users.

**Step 6. Remove the workarounds (1.3),** once you no longer expect to go back.
*Check:* tests, one kind of change at a time.

## How this was checked

Every `ts` block was compiled with both compilers and run on the VM of the same side, unless it says "compiles". Each
block states its result. The provision example, the mixes in 2.1, and the options and messages of 2.4 and 2.6 were run on
both. The .NET host of 2.3 was built and run against 4.3 and 5.0, and the inbox calls were built against both. For
2.7, both bundles were built with `eng/build-wasm.sh` and driven by one page: compile, run, worker, trap, page service,
provisions, and each mix of old and new. The checker of 1.1 reports every program of its test set whose answer changes.

The `ts` blocks and the checker's test set (396 programs) were run on the two toolchains named at the top. The rest was run on the
same install line and on caldril-compiler commits of main from the hours before: the 1,458 programs of 1.1 and the provision
example at `a9da66f3`, and the messages of 2.1, 2.4 and 2.6, the .NET host of 2.3, the repairs of section 3 and the browser
page (main only) at `80511803`. Run on an older main, and not again: the inbox calls, the generated service client, and the
mixes of old and new in the browser.

Not checked: the C API from a C host, strings with half of a surrogate pair and the debugger functions of 2.2 (both read
from the source), and downstream application code.
