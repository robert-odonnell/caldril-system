# TypeScript index, version 1.3

```sh
caldril-index index app.rproj --out app.jsonl
caldril-index index api.ts main.ts --out app.jsonl
caldril-index index view.tsx model.mts components.d.ts --jsx preserve --out ui.jsonl
caldril-index index main.ts --lib lib.es.d.ts --lib lib.dom.d.ts --out browser.jsonl
caldril-index index app/main.ts packages/core/src/index.ts --project-root . --out repo.jsonl
```

Pass one TypeScript project manifest or an ordered list of source files.
Analysis accepts `.ts`, `.tsx`, `.mts`, `.cts` and their TypeScript declaration
files. Use `.tsx` for JSX and `.ts` for angle-bracket assertions. A library
argument names a `.d.ts`, `.d.mts` or `.d.cts` file. JSX component names
resolve as values. Provide declarations for the ambient `JSX` namespace
when querying intrinsic elements or checking element types. For standard
decorators, supply the matching decorator context declarations, such as
those in TypeScript's `lib.decorators.d.ts`, along with their dependencies.
Augmentations in the input files are merged before checking, including
when a consuming file precedes its augmentation in the input list.

Only the project's listed sources and explicitly selected declarations are
inputs. A project reference, import or triple-slash directive never grants
permission to read another source. Omitting `--lib` selects the bundled Caldril
declarations. Repeating it supplies the complete replacement list for analysis.
This option cannot affect compilation. Indexing uses `TypeScriptCompiler.Analyze`
and ends at the checked tree. It can index files with type errors or constructs
outside the Caldril profile. It never emits a module.

Analysis defaults to the fixed TypeScript settings for compilation.
Use `--module`, `--target` and `--jsx` to select TypeScript options for
a different project. For example, `--module preserve --target es2022
--jsx preserve` keeps CommonJS aliases and JSX in a mixed project.
The C# API accepts explicit options through `TypeScriptAnalysisOptions.CompilerOptions`.

## Package names and aliases

By default only relative imports resolve, among the files given, and no
configuration is read. With `--project-root <directory>`, a package name or an
alias also resolves to a listed source, through what the project declares
(`CMP-DRIVER-008(7)`). Every listed source must be inside the directory. The
option changes nothing else: `--module`, `--target` and `--jsx` still select the
settings the sources are checked with.

Only `package.json` and tsconfig files inside the directory are read. Installed
packages (`node_modules`) and files outside the directory are not. The one other
question asked of the disk is whether a file exists, so that a specifier naming a
file that is not listed is known to do so.

The nearest `tsconfig.json` at or around a source whose `files`, `include` and
`exclude` select it governs it. One that does not select it is asked for the
projects it `references`, in order, before the directories around it are tried.
`extends` is followed, a relative path belongs to the file that writes it, and
`${configDir}` is the directory of the extending file. A source no configuration
selects has no aliases, and package names still resolve for it. A specifier is
then tried in this order:

1. `paths`: an exact key, or else the key with the longest text before its `*`.
   Its targets are tried in order, from `baseUrl` or else from the directory of
   the file that writes `paths`.
2. `baseUrl`, as a path below it.
3. The name of the importing file's own package, where that package has `exports`.
4. The name of another package of the project: from the importing file outwards, a
   `file:`, `link:` or `portal:` dependency on a directory, or a member of a
   `package.json`'s `workspaces`. A dependency on an alias, a URL, a repository
   or an archive is not one of the project's packages.

Inside a package, `exports` decides where it is present: subpaths, `*` patterns,
nested conditions in written order, arrays, and `null` for a path withdrawn. The
conditions are `types`, `import` or `require`, `node` for Node's module
resolution, `customConditions` and `default`. A bundler's import uses `import`;
Node's uses the format of the importing file; `import x = require()`, `import()`
and `resolution-mode` choose for themselves. Without `exports`, or with
`moduleResolution: node10`, the package's `types`, `typings` and `main` are tried,
then its index file, and a subpath is a path inside the package. A JavaScript
extension stands for its TypeScript source or declaration.

A package that publishes built output names files the index is not given. A path
under the `outDir` of a tsconfig, or for a declaration its `declarationDir`,
stands for the source at the same place under that project's `rootDir`. The
nearest `tsconfig.json` around the path, with the projects it references, decides.
A composite project that declares no `rootDir` has its own directory. For any
other, the root depends on the whole program, so nothing is inferred. The source
is preferred to a built file on disk. No folder name has a meaning of its own.

A specifier stays unresolved, with the `TS2307` a missing module has, when it
names a file that is not listed, when several packages or sources fit it, or when
nothing declares it. A later candidate is never used in place of a file that
exists. Two workspace packages of one name, and an output with several sources,
are also a diagnostic.

A configuration file that cannot be read or has a setting of the wrong shape is a
`diagnostic` row with code `RILL0111`, a null `path` and a message that starts with
the file's path from the project root. The error limit never omits it. The sources
that file governs resolve no package name or alias; other sources are unaffected.
An `extends` that names an installed package is a warning, and the settings
written in the project's own files apply. `package.json` is strict JSON, and
tsconfig files allow comments and trailing commas.

## Recovery

After a syntax error, analysis may still report symbols in unaffected
statements or class members. It keeps the original diagnostics and offsets.
A severely malformed statement can obscure later declarations. Compilation
never uses an analysis recovery tree.

## Encoding and locations

The stream is UTF-8 without a BOM. Each LF-terminated line contains one JSON
object with a string `kind`. There are no comments or blank lines. All integer
positions and lengths count UTF-16 code units in text after removing an initial
BOM. Offsets start at zero. A range includes `start` and excludes `end`.
A supplementary character occupies two units. Line starts include zero and the
offset immediately following each line break, counting CRLF as one break.

Project paths are relative to the manifest directory. For explicit files use
the common source directory. Logical paths use forward slashes. Source order
is manifest or argument order, followed by explicit library declarations in
argument order. The bundled library is implicit.
An explicit library outside the source root has logical path `@lib/<filename>`.
Source and library paths must be distinct.

Successful indexing returns 0 even when diagnostics are present. The positive
`--error-limit` setting caps diagnostic rows (default 50). The header records
whether any were omitted. The cap never stops parsing, checking or indexing
later files. Diagnostics in library files do not count toward the cap.

Each project source has an allocation budget of its own, counted as the bytes
its parsing, checking and indexing allocate in total, not as live memory
(`CMP-DRIVER-008(3)`). `--allocation-limit <bytes>` sets it (default
1073741824, 1 GiB) and `--allocation-limit unlimited` lifts it. The inputs are
read whole, and together they may not exceed one budget for each input. A source that reaches
its budget, the parser's nesting or work limit or a checker type limit is not
indexed. It keeps its place in `sources` and its `file` row, and one error
`diagnostic` at offset zero of that source names the limit, which the cap never
omits. The analysis then starts again without that source, so no row of the
other sources depends on its partial work: an import of it resolves as an
import of an empty file. Every other source is indexed in full. The index is
written and the command returns 4, after naming each refused source on standard
error.

Bad arguments return 2. Cancellation, input or output errors, a limit reached
by library declarations or by work that belongs to no single source, and
unexpected failures return 1 and write no index. Output is written to a
temporary file in the destination directory and flushed to disk before the
rename.

## Records

Each table row lists all fields besides the required `kind` string. Brackets
denote arrays. `Key` and `Declaration` are nested objects described below.

| kind | Fields and JSON types | Meaning |
| --- | --- | --- |
| `header` | `format` string, `version` string, `truncated` boolean, `toolVersion` string, `libraries` string[], `sources` string[], `configuration` string[] or null | The format is `caldril-typescript-index`, version `1.3`. `truncated` is true if the error limit omitted any diagnostics. Libraries are `["caldril"]` by default or the selected declaration paths. Sources list project paths in input order. `configuration` is null without `--project-root`; with it, the configuration files read, as paths from the project root in ordinal order. |
| `file` | `path` string, `length` integer, `lineStarts` integer[] | Maps UTF-16 offsets to lines for this project source. |
| `symbol` | `key` Key, `name` string, `symbolKind` string, `qualifiedName` string, `exported` boolean, `declarations` Declaration[] | One checker symbol with all its declarations. Named exports count as exports. |
| `reference` | `key` Key, `path` string, `start` integer, `end` integer, `write` boolean, `container` Key or null, `use` string | A use of the symbol. A read-modify-write also counts as a write. `container` is the symbol whose declaration holds the use, or null at the top level of the source. `use` says how the use treats the symbol, as listed below. |
| `edge` | `edgeKind` string, `from` Key or null, `to` Key, `path` string, `start` integer, `end` integer | A relation the checker resolved between two symbols, at the name that makes it, as listed below. A null `from` is the source itself. |
| `type` | `path` string, `start` integer, `end` integer, `display` string, `isError` boolean | Type at a declaration name or a reference to a named value. An error type is distinct from an explicit `any`. |
| `diagnostic` | `path` string or null, `start` integer, `end` integer, `code` string, `category` string, `message` string, `notes` Note[] | Language or source diagnostic. The code is a string such as `TS2322` or `RILL0400`. Categories are `error`, `warning` and `note`. Unlocated diagnostics use a null path and zero offsets. |

A `Note` has the same `path`, `start`, `end` and `message` fields as a diagnostic.
Notes retain their own locations and order. A diagnostic without notes uses
an empty array.

File, reference, type and edge rows cover project sources. Each library symbol
referenced by a project source has a symbol row. Its declarations may point
into the supplied library files. There are no rows for unused library names.

One name can stand for several symbols. A use of a property of a union or an
intersection, or of a type made from one, has a `reference` row for each
property declared for it, all with the same range, `container` and `use`. A
call through such a property has a `calls` edge for each. A name still has at
most one `type` row. A property the checker makes from no declaration, such as a
tuple's `length` or a member of `Record<"a", T>`, has a symbol row whose
`declarations` are empty. So do a module named by `import * as ns` and each
symbol of the bundled Caldril library, whose declarations are not in a listed
source.

Two kinds of name declare a second symbol. The name in `{ name }` is a reference
to the variable and the declaration of the property. A parameter property such as
`constructor(readonly name: string)` declares a property and a parameter, both at
that name; the constructor's body refers to the parameter and `this.name` to
the property.

A member with a computed name is declared at its brackets, as at `[key]` in
`[key]() {}`, and a literal key at the literal. Its name is its key's literal
value: `run` where `key` is a constant `"run"`. A key that is a symbol, or whose
value the checker does not know, names the member as written, as in
`[Symbol.iterator]`.

A container is the innermost declaration around the use that declares a symbol
with a row: a function, method, class, interface, namespace, variable or object
literal property, for example. A parameter or type parameter is never a
container: a use in its default or constraint belongs to its function or type.
A reference's `use` is one of these:

| use | The reference |
| --- | --- |
| `call` | is the callee of a call, a tagged template or a decorator, or names the component of a JSX element: `f()`, `o.f()`, `o["f"]()`, ``tag`…` ``, `@d`, `<View />`. An intrinsic element such as `<div />` calls nothing. An index that is not a literal is read: `fs[i]()` calls no name. |
| `construct` | is the callee of `new`. |
| `type` | stands in a type position, including an implemented interface and an interface's base. A `typeof` query reads a value. |
| `import` | is a name in an import declaration or `import x = …`. |
| `export` | is a name in an export specifier, `export * as ns` or `export default` and `export =` of a name. |
| `write` | assigns the symbol, as `write` says. |
| `read` | is any other use, such as a class's base in `extends`. |

An edge's `edgeKind` is one of these. Each edge's ends have symbol rows, so an
edge to a symbol that no project source names is not written.

| edgeKind | from → to, at |
| --- | --- |
| `declares` | the container of a declaration → the symbol it declares, at the declaration's name. Overloads and merged declarations each have their own row. A declaration at the top level of a source has none. An assignment declaration `C.member = …` is declared by its receiver. |
| `extends` | a class or interface → the symbol its `extends` clause names, at the last name of that clause's entry. A base that is not a name, such as a mixin call, has no row. |
| `implements` | a class → the interface its `implements` clause names, at the last name. |
| `calls` | the container of a call → the symbol its callee names, at that name, for each `call` and `construct` reference. `super(…)` calls the base class, at `super`. A call whose callee is not a name has no row. |
| `reexports` | the container of an export declaration, null at the top level → each symbol it re-exports from another module. `export { a } from` and `export { a as b } from` are at the name `a`, `export * as ns from` at `ns`, and `export { a }` of a name another source declares at `a`. `export * from` re-exports each name of the module except `default`, once for each symbol, at the module specifier. An unresolved module re-exports nothing. |

A `Declaration` has `path` (string), `start` and `end` (integers) and `key`
(the declaration's Key). A `Key` has four strings, `path`, `qualifiedName`,
`kind` and `disambiguator`. The kind identifies a variable, class, function,
type alias or other `TypeScriptSymbolKind`. Compare the four fields as a tuple,
using ordinal comparisons. An alias that resolves to an imported symbol uses
the target's identity. In an `export =` module a property and a separately
exported interface can share one import name. Type annotations and type-only
specifiers refer to the interface key. Value uses, `typeof` queries and
ordinary import specifiers refer to the property key. Repeated imports reuse
these keys. A source that re-exports a value and declares an exported type of
the same name has one symbol for that name, whose declarations are the export
specifier and the type. The export specifier also refers to the value it
re-exports, an ordinary import specifier refers to both, and every other use
refers to the value or the type. A merged symbol has a single canonical declaration
path and qualified name. Same-name bindings in the same container get distinct
ordinals in declaration order, and symbols without a declaration come after
them, so no use of a name changes the key of a declared symbol. Each overload or merged declaration has its own path, with the
symbol ordinal, declaration kind and part number in its disambiguator.
Offsets, timestamps and checker allocation ids never enter a key. Inserting
unrelated source above a declaration preserves identity. Renames, moves,
or reordering among otherwise indistinguishable declarations can change keys.

## Ordering and compatibility

The header comes first, followed by all file records. Group the remaining
records by input file in order. Within each group sort by start position and
then by key, using ordinal comparison of the kind string as a tie break. An edge's key is its `to`; edges
at the same offset with the same `to` sort by `edgeKind` and then by `from`, null first. A diagnostic without a key precedes keyed rows at the same offset. A symbol is positioned at
its first occurrence. Put unlocated diagnostics last. Equal inputs with the
same tool and options produce the same bytes. With `--project-root` the inputs
include the configuration files and which files exist.

Adding a field or a row kind increments the minor version. Removing a field
or changing its name, type, meaning or representation increments the major
version. Readers ignore unfamiliar fields and row kinds of a compatible major
version and reject unsupported major versions.

Version 1.2 adds `edge` rows and the reference fields `container` and `use`.
Every 1.1 row and field keeps its meaning, so a 1.1 reader that ignores what
it does not know reads a 1.2 index as the 1.1 index of the same sources. An
`edge` row has no `key` field and names its symbols `from` and `to`, so no
reader that selects rows by their key can take an edge for a reference.

Version 1.3 adds the header field `configuration`. Without `--project-root` every
other line is the 1.2 index of the same sources.
