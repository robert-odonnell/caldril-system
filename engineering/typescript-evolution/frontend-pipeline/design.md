# A checked TypeScript tree and a mandatory Caldril profile

## Contract

A caller can ask a language question even about a program that can never run on Caldril.
Only the compilation API can request code generation. The entry points share the grammar,
AST adapter, binder and ported TypeScript checker. The compiler owns the additional
host policy, profile checks and target-specific representations.

```text
logical sources -> syntax and AST -> bound and checked sources
                                         |
                                         +-> read-only semantic queries
                                         |
                      compile / inspect  +-> Caldril profile -> diagnostics and metadata
                                                  |
                              compile, clean only +-> lower -> emit -> verify
```

The analysis result has no image, compiler, lowering method or conversion to a
compilation. There is no skip-profile switch. A profile success belongs to one
checked program, including its libraries and extension inputs. Both passes of
an additive compilation must earn it separately. The metadata path still checks
the profile and stops before lowering. A caller that edits text starts again.

## What changes

At compiler revision `1fc2953d`, `TypeScriptCompiler.RunStages` drops a file
on a syntax refusal or an adapter exception. It can return before binding any
other file. `CheckerTypes` combines type queries, selected TypeScript errors,
and target-specific checks. `ProfileCheck` prunes entire erroneous subtrees.
`Lowerer` accepts a raw source or project, can be created before profile checks,
and publishes both kinds of refusal. The diagnostic model already has the
two refusal values and the command line already serializes them. Reuse those.

### 1. Syntax and AST

Keep RDPG and the upstream-shaped AST. Distinguish malformed source, resource
limits and adapter defects from valid syntax outside the target language.
Report real syntax errors with their spans. Keep other files available. Preserve
the original tokens and trivia with each parsed file so a later pass can inspect
line separators, directives and tagged-template escapes without re-lexing.
Use the concrete node kind, child order and full UTF-16 range from the pinned
parser for every source it parses without recovery. Include the punctuation
that the upstream AST retains. A missing grammar conversion is an adapter
defect and must identify the rule. Do not substitute an empty or opaque node
for a valid construct.

### 2. Binding and checking

Bind all available files. Visit children even if their parent is outside the
profile. Ask the checker for its error type where a meaning is missing and
continue checking siblings and children. Never infer a usable runtime type
from a failed query. Keep genuine checker defects, cancellation, type expansion,
allocation and recursion limits distinct from ordinary type errors.

Choose the TypeScript options and source paths before parsing. Analysis and
compilation default to the same fixed options. An analysis caller may supply
explicit fixture options. The analysis host resolves logical paths against the
supplied files without reading a filesystem or linking modules. The project
host also supplies its references' generated declarations and resolutions.

Both paths check the bound files as a single TypeScript program and collect
its diagnostics before querying symbols. Analysis honors comment directives.
Compilation retains the errors they consume. The index navigates the checked
program directly. The profile evaluates refinements with separate caches on
the same bound sources. It checks stricter assignment rules only after the
language check. Storage inference and additional control-flow paths cannot
discharge a language error. A diagnostic can disappear only under section 5
absence or section 6 library typing. If later type queries introduce errors
after acceptance, discard all output and report an internal compiler error.
The existing checker port and grammar bound language fidelity.
The repository ships its own library declarations. The source path selects
TSX syntax for `.tsx` files. The native parser comparison below measures
selected syntax and AST properties separately from checker behavior.

### Semantic API for indexers

Build this public C# API in `Caldril.TypeScript.Frontend`. Each call produces one read-only snapshot.

```csharp
TypeScriptCompiler.Analyze(ImmutableArray<TypeScriptSourceFile> files,
    CancellationToken cancellationToken = default) -> TypeScriptAnalysis
TypeScriptCompiler.Analyze(ImmutableArray<TypeScriptSourceFile> files,
    TypeScriptAnalysisOptions options, CancellationToken cancellationToken = default) -> TypeScriptAnalysis

TypeScriptAnalysisOptions
    ImmutableArray<TypeScriptSourceFile> LibraryDeclarations
    CompilerOptions? CompilerOptions
    int DiagnosticErrorLimit
    long QueryAllocationLimit
    long SourceAllocationLimit
    bool CollectOccurrences
    TypeScriptModuleResolver? ModuleResolver

TypeScriptAnalysis
    ImmutableArray<string> SourcePaths
    DiagnosticSnapshot Diagnostics
    bool LimitExceeded
    ImmutableArray<Diagnostic> Refusals
    ImmutableArray<TypeScriptOccurrence> GetOccurrences(CancellationToken cancellationToken = default)
    ImmutableArray<TypeScriptOccurrence> GetProjectOccurrences(CancellationToken cancellationToken = default)
    ImmutableArray<TypeScriptEdge> GetProjectEdges(CancellationToken cancellationToken = default)
    ImmutableArray<TypeScriptSymbol> Symbols
    TypeScriptSymbol? SymbolAt(string path, int position, CancellationToken cancellationToken = default)
    TypeScriptTypeInfo? TypeAt(string path, int position, CancellationToken cancellationToken = default)

TypeScriptSymbol
    string Name
    TypeScriptSymbolKind Kind
    string QualifiedName
    bool IsExported
    TypeScriptSymbolKey Key
    ImmutableArray<TypeScriptSymbolKey> DeclarationKeys
    ImmutableArray<SourceSpan> Declarations
    ImmutableArray<SourceSpan> References

TypeScriptOccurrence
    TypeScriptSymbol Symbol
    SourceSpan Span
    bool IsDeclaration
    bool IsWrite
    TypeScriptTypeInfo? Type
    TypeScriptSymbol? Container
    TypeScriptUse Use

TypeScriptSymbolKey
    string Path
    string QualifiedName
    TypeScriptSymbolKind Kind
    string Disambiguator

TypeScriptTypeInfo
    string Display
    bool IsError
```

Paths are case-sensitive project-relative names. Positions and half-open
spans count UTF-16 code units in the source after stripping a leading BOM.
Source ids start at one in input order. A position selects the innermost
applicable syntax, with null for a missing site. An error type has
`IsError = true`, distinct from the written type `any`. Results refer to
the same symbol object within a snapshot. Preserve shadowing and merged
declarations. Resolve import aliases to their targets when available. List
name spans in source order and include only occurrences in supplied sources.
Unresolved uses have no invented declaration. Diagnostics describe the
source and semantic errors even if the profile would reject the file.
Use logical paths, lexical containers and source names for keys. Use a
canonical declaration path for a symbol spanning files. Give a merged symbol
one identity. Return a declaration key alongside each declaration range,
distinguishing overloads and merged parts by declaration kind and ordinal
within that group. Disambiguate shadowing, including anonymous scopes.
Neither offsets nor checker allocation ids belong in a key. Rechecking and
inserting comments or unrelated top-level declarations preserve keys.
Renaming, moving, or reordering same-name overloads may change them.
Export status describes exposure through a module's exports including named
export lists. Class members are distinct from their containing class.

Default library declarations select the bundled Caldril environment. A supplied
array replaces that environment, with an empty array meaning no ambient
library. The caller can pass multiple declaration texts, for example ES and DOM
declarations. Parse, bind and check them in the snapshot, with no ambient
filesystem access. Append their paths to SourcePaths after the project paths. The implicit bundled library has no source id. Only analysis
The [caldril-index index command](index-format.md) serializes this snapshot. It is a terminal consumer with no compilation path.

Order diagnostics by the original input file index and then ascending UTF-16
start. Use stable ties, keep notes and fixes attached, and put unlocated
diagnostics last. Do this on the returned snapshot, including extension
passes, early failures, metadata and analysis. Keep diagnostic collection
bounded and preserve the limit indicator.

### 3. Profile

Use the checked nodes, symbol identity and translated types. Collect independent
violations across files, including nested declarations. Avoid cascading errors
from types the checker could not resolve. Retain precise locations and fixes,
the diagnostic limit, and the two published categories (CMP-SOURCE-006).

| Finding | Category | Example |
| --- | --- | --- |
| TypeScript or source error | None | A missing name or a bad escape in an untagged template |
| Deliberate Caldril restriction | OutOfProfile | Dynamic scope in a with statement |
| Missing implementation | NotBuiltYet | A parameterized generator resume environment |
| Broken compiler invariant | None, internal error | A checked construct reaches a missing lowering case |

Inspect lexical facts, checked declarations, values and calls.
Distinguish a missing representation from a forbidden language feature in the
message itself. Move representability tests from lowering to predicates over
the checked input, including constraints on carriers, class members, closures,
iteration and runtime calls. Reuse semantic predicates where the lowering
algorithm also needs them. Check module contracts, shapes, initialization
order and required export declarations before accepting the project.
The visitor must never generate executable IR to discover a refusal.
Keep generated and imported declarations under the same fail-closed policy.

### 4. Lowering

Use a sealed `ProfiledProject` with a private constructor. Its sole factory
runs the profile and returns null for errors or inspection. It holds the
approved layout, type answers, spans and publication data. The sole
`Lowerer` constructor requires this type and the HIL flow. `EmitModule` publishes the function
bodies HIL supplies; a source body without one is an internal error. C# rejects a call with a raw file,
layout or analysis snapshot. Remove entry points taking
unchecked source. Only create the lowerer after checking the complete error
state. A missed case is a compiler defect. Report an internal error at the
construct, name the construct and stop before publishing a module. Preserve
separate resource, link and verification failures. A missing result cannot be
interpreted as success. Keep final backend and module verification checks.

## Refusal inventory

[refusals.csv](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/refusals.csv) records 1,679 sites at compiler `1fc2953d`.
File names are relative to `src/csharp/Caldril.TypeScript.Frontend`. Lines and columns
are one-based. The rule column quotes the source expression, including dynamic
messages and references to shared reasons. The home is the proposed owner of
the decision. Retain guards against compiler bugs at their point of use.

| Phase | Sites |
| --- | ---: |
| Syntax | 18 |
| AST | 50 |
| Checker seam | 355 |
| Profile | 129 |
| Project | 90 |
| Lowering | 948 |
| Stub | 86 |
| Driver | 3 |
| **Total** | **1,679** |

| Site kind | Count |
| --- | ---: |
| OutOfProfile | 165 |
| NotBuiltYet | 516 |
| Unclassified | 641 |
| Predicate | 165 |
| Invariant | 104 |
| TypeScript | 65 |
| Dependency | 22 |
| Resource | 1 |

Count distinct source sites, including reason producers, calls through wrappers
and defensive checks. A predicate and its caller can describe the same rule.
Unclassified means the old site has no literal refusal tag or obtains one
from data. Trace the reason and preserve the applicable rule. The inventory
includes adjacent language errors and guards for review, excluding ordinary
upstream checker diagnostics, bookkeeping of refused bindings, VM traps
and warning-only reports. The two public refusal kinds stay unchanged.

## Diagnostics that change

| Existing test | Before | After |
| --- | --- | --- |
| `Binding/AstAndBinderTests.SyntaxOutsideTheTrialIsRefusedByRule` | Building `with (o) { }` throws `UnsupportedSyntaxException` with rule `WithStatement`. | `WithPreservesItsExpressionAndNestedDeclaration` expects a with node, the expression, block parent, nested binding and later binding. Compilation still refuses the with statement. |
| `LexerTests.WhitespaceIsEcmaScriptsNotDotnets` | `a\u0085b` gives Identifier, Error, Identifier, EndOfInput and one diagnostic naming U+0085. | `WhitespaceFollowsTheTypeScriptScanner` expects Identifier, Identifier, EndOfInput, no newline before the second identifier, zero lexer diagnostics. The profile reports U+0085. |

Preserve the single primary diagnostic in
`LoweringOverTheAstTests.ShapesTheAdapterDoesNotBuildAreRefusedAtTheirSource`
for the with head and decorator. Analysis can also report TS2304 there.
The lowering fixture in `UnionsAndNarrowingTests` must acquire the new
profile result. Its diagnostic expectations stay the same. Tests of multiple
errors should compare source order. The drift guard must fail even when an
ordinary negative test checks only that no image was returned.

### Native TypeScript follow-up

| Original test | Before | After |
| --- | --- | --- |
| `ParserCoverageTests.DeferredFormsAreSyntaxErrorsNotMisreadings` | A regexp after an if header, a regexp after an arrow body on the preceding line and a parameter default using `await` each produce a syntax diagnostic. | `ContextResolvesSlashAndAwaitAmbiguities` requires no syntax diagnostic in any of the three cases. |
| `GrammarGapsTests.AConditionalThatWouldReadEitherWayIsASyntaxError` | Compilation reports `ExpectedToken`. | `AConditionalThatWouldReadEitherWayIsRefusedByTheProfile` expects `OutOfProfile` with “ambiguous arrow return type”. The AST places the typed arrow in the true branch. |
| `FrontendPipelineTests.OpaqueParentStillExposesItsCheckedChildrenAndLaterDeclarations` | The computed import has the error type. | `ComputedImportStillExposesItsCheckedChildrenAndLaterDeclarations` expects `Promise<any>` and retains TS2304 on the unresolved name. |
| `AstAndBinderTests.OpaqueExpressionsKeepBoundChildrenAndSourceRanges` | An opaque wrapper owns the arrow argument. | `DynamicImportsKeepBoundChildrenAndSourceRanges` requires a call with an import keyword and the same source range and child bindings. |
| `ProfileSyntaxTests.OpaqueExpressionsDoNotHideNameErrorsOrLoseTypedChildren` | The test inspects an opaque import. | `DynamicImportsDoNotHideNameErrorsOrLoseTypedChildren` inspects the call and still requires TS2304, TS2322 and the typed child. |
| `DeclarationDiagnosticTests.RefuseBeforeLowering` with a newline after throw | The AST builder reports “same line”. | The checker reports TS1142 “Line break not permitted here.” |
| `DeclarationDiagnosticTests.RefuseBeforeLowering` with an identifier as a module specifier | The AST builder reports “string literal”. | The checker reports TS1141 “String literal expected.” |
| `LoweringOverTheAstTests.ShapesTheAdapterDoesNotBuildAreRefusedAtTheirSource` | The catch initializer error starts at `catch (e`. | TS1197 starts at the initializer `1`. |
| `ExtendsContinuationTests.OrdinarySuffixNodesRetainTheOriginalProfileLocation` | A tagged base appears as a call. | It remains a tagged template through checking. The profile still refuses the computed base at its original position. |

| Binder and profile tests | Before | After |
| --- | --- | --- |
| `ProfileRefusalBatchTests.ExistingTypeScriptErrorsCarryGuidance` for `let await = 1;` | Expected a TypeScript error with no refusal category and the ES module advice. | `AwaitInAScriptGetsModuleGuidanceOnlyWhenCompiling` checks that analysis binds the script variable without error. Compilation still reports one TS1359 with `OutOfProfile` and the ES module advice. |
| `ProfileRefusalBatchTests.PrimitiveIsRefusedInObjectAndInterfaceSlots` for `interface Empty {} const value: Empty = true;` | Compilation emitted a generic annotation error and the specific conversion refusal. | Only the specific primitive-as-object refusal is shown, as the test requires. The generic error remains when the initializer has no specific refusal. |
| `FlowNarrowingTests.AFalsyNonNullishLeftOperandOfNullishCoalescingReachesTheFalseBranch` | The test used the later control-flow fix for every bind. | Compilation retains all existing assertions. Analysis also checks the pinned result of `undefined` for `a` on the false branch of `if (a ?? b)` when `a` is a boolean or undefined. |

### Corpus diagnostic order

The following 11 of the 73 original program baselines change only in order.
Each row lists the complete sequence of source positions and diagnostic codes.
Messages, locations, categories, notes and multiplicities are unchanged.
Diagnostics at the same position retain their previous order.

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded`

| Program | Prior sequence | New sequence |
| --- | --- | --- |
| `alphametics` | `alphametics.ts:21:7 TS2348`, `alphametics.ts:22:15 TS2348`, `alphametics.ts:68:39 TS2532`, `alphametics.ts:19:10 RILL0350`, `alphametics.ts:25:41 RILL0350` | `alphametics.ts:19:10 RILL0350`, `alphametics.ts:21:7 TS2348`, `alphametics.ts:22:15 TS2348`, `alphametics.ts:25:41 RILL0350`, `alphametics.ts:68:39 TS2532` |
| `crypto-square` | `crypto-square.ts:59:5 TS2322`, `crypto-square.ts:31:49 TS2537`, `crypto-square.ts:40:23 TS18048`, `crypto-square.ts:41:25 TS18048` | `crypto-square.ts:31:49 TS2537`, `crypto-square.ts:40:23 TS18048`, `crypto-square.ts:41:25 TS18048`, `crypto-square.ts:59:5 TS2322` |
| `etl` | `etl.ts:7:9 TS2339`, `etl.ts:9:26 TS18048`, `etl.ts:6:3 RILL0350` | `etl.ts:6:3 RILL0350`, `etl.ts:7:9 TS2339`, `etl.ts:9:26 TS18048` |
| `flower-field` | `flower-field.ts:41:31 TS2322`, `flower-field.ts:41:31 TS2769`, `flower-field.ts:37:10 RILL0350`, `flower-field.ts:25:20 RILL0350` | `flower-field.ts:25:20 RILL0350`, `flower-field.ts:37:10 RILL0350`, `flower-field.ts:41:31 TS2322`, `flower-field.ts:41:31 TS2769` |
| `knapsack` | `knapsack.ts:65:19 TS2348`, `knapsack.ts:69:11 TS2345`, `knapsack.ts:73:38 TS2345`, `knapsack.ts:42:7 RILL0350`, `knapsack.ts:62:7 RILL0350` | `knapsack.ts:42:7 RILL0350`, `knapsack.ts:62:7 RILL0350`, `knapsack.ts:65:19 TS2348`, `knapsack.ts:69:11 TS2345`, `knapsack.ts:73:38 TS2345` |
| `minesweeper` | `minesweeper.ts:41:31 TS2322`, `minesweeper.ts:41:31 TS2769`, `minesweeper.ts:37:10 RILL0350`, `minesweeper.ts:25:20 RILL0350` | `minesweeper.ts:25:20 RILL0350`, `minesweeper.ts:37:10 RILL0350`, `minesweeper.ts:41:31 TS2322`, `minesweeper.ts:41:31 TS2769` |
| `ocr-numbers` | `ocr-numbers.ts:5:17 RILL0350`, `ocr-numbers.ts:39:16 TS2339`, `ocr-numbers.ts:48:19 TS2345`, `ocr-numbers.ts:48:5 RILL0350` | `ocr-numbers.ts:5:17 RILL0350`, `ocr-numbers.ts:39:16 TS2339`, `ocr-numbers.ts:48:5 RILL0350`, `ocr-numbers.ts:48:19 TS2345` |
| `scrabble-score` | `scrabble-score.ts:39:5 RILL0350`, `scrabble-score.ts:39:15 TS2532`, `scrabble-score.ts:35:10 RILL0350` | `scrabble-score.ts:35:10 RILL0350`, `scrabble-score.ts:39:5 RILL0350`, `scrabble-score.ts:39:15 TS2532` |
| `state-of-tic-tac-toe` | `state-of-tic-tac-toe.ts:5:24 TS2348`, `state-of-tic-tac-toe.ts:36:36 TS7006`, `state-of-tic-tac-toe.ts:37:36 TS7006`, `state-of-tic-tac-toe.ts:3:22 RILL0350`, `state-of-tic-tac-toe.ts:4:22 RILL0350` | `state-of-tic-tac-toe.ts:3:22 RILL0350`, `state-of-tic-tac-toe.ts:4:22 RILL0350`, `state-of-tic-tac-toe.ts:5:24 TS2348`, `state-of-tic-tac-toe.ts:36:36 TS7006`, `state-of-tic-tac-toe.ts:37:36 TS7006` |
| `wordy` | `wordy.ts:48:57 TS2345`, `wordy.ts:21:40 TS2345`, `wordy.ts:31:8 RILL0350` | `wordy.ts:21:40 TS2345`, `wordy.ts:31:8 RILL0350`, `wordy.ts:48:57 TS2345` |

#### `HostProgramCorpusTests.NodeProgramIsRefusedAsRecorded`

| Program | Prior sequence | New sequence |
| --- | --- | --- |
| `json-config` | `main.ts:1:30 TS2307`, `main.ts:16:22 TS2304`, `main.ts:17:22 TS2304`, `main.ts:5:56 RILL0350`, `main.ts:5:77 RILL0350` | `main.ts:1:30 TS2307`, `main.ts:5:56 RILL0350`, `main.ts:5:77 RILL0350`, `main.ts:16:22 TS2304`, `main.ts:17:22 TS2304` |

### Additional corpus diagnostics

These 8 original programs remain rejected. All prior diagnostics remain
byte-for-byte intact. Each case lists the old and new source order followed
by the exact additions to its `original/expected-diagnostics.txt` file.

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `palindrome-products`

The array assertion cannot establish the two positions of a tuple. Its operand also sorts numbers without a comparator.

- Previous sequence — `palindrome-products.ts:24:23 TS2345`, `palindrome-products.ts:53:15 RILL0350`, `palindrome-products.ts:20:21 RILL0350`, `palindrome-products.ts:25:5 RILL0350`, `palindrome-products.ts:39:5 RILL0350`, `palindrome-products.ts:77:27 RILL0350`, `palindrome-products.ts:88:8 RILL0350`, `palindrome-products.ts:91:44 RILL0350`, `palindrome-products.ts:66:14 RILL0350`, `palindrome-products.ts:78:22 RILL0350`
- New sequence — `palindrome-products.ts:20:21 RILL0350`, `palindrome-products.ts:20:21 RILL0350`, `palindrome-products.ts:24:23 TS2345`, `palindrome-products.ts:25:5 RILL0350`, `palindrome-products.ts:39:5 RILL0350`, `palindrome-products.ts:53:15 RILL0350`, `palindrome-products.ts:66:14 RILL0350`, `palindrome-products.ts:77:27 RILL0350`, `palindrome-products.ts:78:22 RILL0350`, `palindrome-products.ts:88:8 RILL0350`, `palindrome-products.ts:91:44 RILL0350`

```text
palindrome-products.ts:20:21: RILL0350 NotBuiltYet The new TypeScript compiler does not support a tuple assertion whose positions and length are not statically verified yet.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `poker`

The inferred type of the local variable has numeric record keys. The prior diagnostics name the declaring signature and explicit annotation.

- Previous sequence — `poker.ts:174:42 RILL0350`, `poker.ts:175:17 RILL0350`, `poker.ts:39:18 RILL0350`
- New sequence — `poker.ts:38:9 RILL0350`, `poker.ts:39:18 RILL0350`, `poker.ts:174:42 RILL0350`, `poker.ts:175:17 RILL0350`

```text
poker.ts:38:9: RILL0350 NotBuiltYet The new TypeScript compiler does not support a variable of type 'Record<number, number>' yet.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `react`

The uninitialized module variable is read by a function and its type excludes undefined.

- Previous sequence — `react.ts:95:23 RILL0350`, `react.ts:224:7 RILL0350`, `react.ts:230:7 RILL0350`, `react.ts:230:7 RILL0350`, `react.ts:235:7 RILL0350`, `react.ts:155:8 RILL0350`
- New sequence — `react.ts:95:23 RILL0350`, `react.ts:101:5 RILL0350`, `react.ts:155:8 RILL0350`, `react.ts:224:7 RILL0350`, `react.ts:230:7 RILL0350`, `react.ts:230:7 RILL0350`, `react.ts:235:7 RILL0350`

```text
react.ts:101:5: RILL0350 OutOfProfile A module-level variable that a function or another file uses needs an initializer in this profile, or a type that includes 'undefined': the function may run, or the file read it, before it is assigned.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `run-length-encoding`

The array passed to `join` has unknown elements. The existing argument type error concerns a separate call to `Number`.

- Previous sequence — `run-length-encoding.ts:9:29 TS2345`, `run-length-encoding.ts:2:28 RILL0350`
- New sequence — `run-length-encoding.ts:2:28 RILL0350`, `run-length-encoding.ts:9:12 RILL0350`, `run-length-encoding.ts:9:29 TS2345`

```text
run-length-encoding.ts:9:12: RILL0350 OutOfProfile 'join' requires every element of 'unknown[]' to have text. Objects must declare an accessible 'toString(): string' callable without arguments.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `tournament`

The string comparison uses locale data unavailable to a Caldril program.

- Previous sequence — `tournament.ts:55:30 TS2532`, `tournament.ts:64:9 TS18048`, `tournament.ts:64:26 TS18048`, `tournament.ts:65:14 TS18048`, `tournament.ts:65:39 TS18048`, `tournament.ts:67:12 TS18048`, `tournament.ts:67:27 TS18048`, `tournament.ts:36:9 RILL0350`
- New sequence — `tournament.ts:36:9 RILL0350`, `tournament.ts:55:30 TS2532`, `tournament.ts:64:9 TS18048`, `tournament.ts:64:26 TS18048`, `tournament.ts:65:14 TS18048`, `tournament.ts:65:14 RILL0350`, `tournament.ts:65:39 TS18048`, `tournament.ts:67:12 TS18048`, `tournament.ts:67:27 TS18048`

```text
tournament.ts:65:14: RILL0350 OutOfProfile String.localeCompare requires locale-specific collation data. The profile has no locale or collation data.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `word-search`

The return types, parameter and assertion use a union of incompatible dictionary types. The existing object literal ambiguity remains.

- Previous sequence — `word-search.ts:140:16 TS2339`, `word-search.ts:183:35 TS2345`, `word-search.ts:83:7 RILL0350`, `word-search.ts:183:23 RILL0350`, `word-search.ts:187:7 RILL0350`
- New sequence — `word-search.ts:83:7 RILL0350`, `word-search.ts:140:16 TS2339`, `word-search.ts:176:6 RILL0350`, `word-search.ts:178:7 RILL0350`, `word-search.ts:179:9 RILL0350`, `word-search.ts:183:23 RILL0350`, `word-search.ts:183:35 TS2345`, `word-search.ts:187:7 RILL0350`, `word-search.ts:187:7 RILL0350`

```text
word-search.ts:176:6: RILL0350 NotBuiltYet The new TypeScript compiler does not support this return type yet.
word-search.ts:178:7: RILL0350 NotBuiltYet The new TypeScript compiler does not support this return type yet.
word-search.ts:179:9: RILL0350 NotBuiltYet The new TypeScript compiler does not support the parameter 'accum' of type '{ [word: string]: Result; } | { [word: string]: undefined; }' yet.
word-search.ts:187:7: RILL0350 NotBuiltYet The new TypeScript compiler does not support 'as' to the type '{ [word: string]: Result; } | { [word: string]: undefined; }' yet.
```

#### `ExercismCorpusTests.VerbatimSolutionFailsAsRecorded` for `yacht`

The computed key in the object literal and the index on the right are separate numeric key uses.

- Previous sequence — `yacht.ts:35:17 RILL0350`, `yacht.ts:34:7 RILL0350`
- New sequence — `yacht.ts:34:7 RILL0350`, `yacht.ts:35:7 RILL0350`, `yacht.ts:35:17 RILL0350`

```text
yacht.ts:35:7: RILL0350 OutOfProfile Dictionary keys are strings in this profile and are never coerced: use Map<K, V> for other keys.
```

#### `HostProgramCorpusTests.NodeProgramIsRefusedAsRecorded` for `module-url`

The parsed `import.meta` now allows checking the rest of this file. The profile still rejects that expression.

- Previous sequence — `main.ts:3:50 RILL0350`
- New sequence — `main.ts:1:30 TS2307`, `main.ts:3:18 TS2304`, `main.ts:3:50 RILL0350`, `main.ts:4:13 TS2304`

```text
main.ts:1:30: TS2307 none Cannot find module 'node:fs'. The project lists the files main.ts and references the modules Std.\nTypeScript profile: Node's file APIs are unavailable. Import with 'import { Fs } from "Std/Std"', then call 'Fs.readAllText(path)' or 'Fs.writeAllText(path, text)'.
main.ts:3:18: TS2304 none Cannot find name 'URL'.
main.ts:4:13: TS2304 none Cannot find name 'readFileSync'.\nTypeScript profile: Node's file APIs are unavailable. Import with 'import { Fs } from "Std/Std"', then call 'Fs.readAllText(path)' or 'Fs.writeAllText(path, text)'.
```

## Document changes

Proposed replacements in the two phase-3 documents and
`spec/40-compiler/02-source-projects-and-diagnostics.html`. Only the following
blocks change. Keep the published text pending owner review.

### 03-profile.html

Before

```html
<p>Every rule a program is subject to is written here (the owner's rule: no hidden rules).
A program meets two kinds of refusal, and each diagnostic says which:</p>
```

After

```html
<p>Every rule a program is subject to is written here (the owner's rule: no hidden rules).
The compiler checks TypeScript first. It then checks the Caldril profile on the typed program.
Compilation always runs the profile before lowering. Analysis alone can answer questions about a program outside the profile and cannot produce a module.
The profile reports two kinds of refusal. Each diagnostic says which.</p>
```

Before

```html
<h2>10. Class members, overrides and lowering's other rules</h2>
```

After

```html
<h2>10. Class members, overrides and other representation rules</h2>
```

### 03a-profile-in-brief.html

Before

```html
<p>Types decide how values are stored, so the compiler refuses what it cannot type exactly.
Most refusals name the fix.</p>
```

After

```html
<p>Types decide how values are stored. After checking TypeScript, the compiler checks every program against the Caldril profile before generating code.
Each refusal says whether the profile excludes the construct or the compiler cannot build it yet.
Most refusals name the fix. Analysis can still show declarations, references and types in a refused program.</p>
```

### CMP-SOURCE-006

Before

```html
<li id="CMP-SOURCE-006(4)" data-kind="clause">An error that refuses a construct says which kind of refusal it is: out of the profile, for a construct its language or profile excludes for good, or not built yet, for one the compiler cannot represent yet.
No other diagnostic names a refusal kind.</li>
```

After

```html
<li id="CMP-SOURCE-006(4)" data-kind="clause">An error that refuses a construct says which kind of refusal it is: out of the profile, for a construct its language or profile excludes for good, or not built yet, for one the compiler cannot represent yet.
No other diagnostic names a refusal kind.
For TypeScript, the profile pass reports both kinds before lowering.
A failure to represent a construct after that pass succeeds is an internal compiler error that names the construct and prevents module output.</li>
<li id="CMP-SOURCE-006(5)" data-kind="clause">TypeScript diagnostics are reported in source file input order, then by increasing start position within each file.
Diagnostics at the same position retain their emission order. Diagnostics without a source follow the located diagnostics.</li>
```

## Risks

* Predicates can diverge from lowering for instantiated generics, overloads,
  closure capture and imported contracts. Share semantic tests, check negative
  fixtures through metadata and run the entire corpus under a drift guard.
* An omitted child can hide a nested refusal or lose a declaration. Compare
  child order, parent links, spans, flags and values with the native parser.
  Report an unmapped grammar rule as an adapter defect.
* Additional checker queries can change diagnostics or consume the allocation
  budget. Retain cancellation, check repeated calls and compare suite results
  with the pinned tree. Keep the Caldril-specific relation separate from analysis.
* Anonymous scopes and merged declarations can cause key collisions. Test
  identical names, overloads, reordered files and edits above declarations.
  Supplied libraries are per snapshot and must never pollute compilation.
* Syntax coverage and the ported checker can lag upstream. Record unsupported
  grammar cases explicitly and avoid treating a recovery node as valid code.

## Questions for the owner

The first option in each row is recommended and is the working choice.

| Question | Recommended | Alternative |
| --- | --- | --- |
| How should overload identities behave after overload reordering? | Preserve ordinals across unrelated edits and document reorder sensitivity. | Derive canonical signatures and track matching across edits. |
| How should an analysis caller add ambient declarations? | Supply a complete replacement list, with Caldril as the default. | Merge caller declarations with Caldril and report any collisions. |
| When should the proposed normative text take effect? | After reviewing the tests and patch series. | Publish the replacements as a separate documentation change before integrating the compiler. |

## Staged plan and acceptance

Paths below are under `src/csharp/Caldril.TypeScript.Frontend` and
`tests/Caldril.TypeScript.Frontend.Tests` unless qualified. Build each compiler commit
and keep the compiler usable between commits.

| Stage | Files | New checks and existing tests | Acceptance |
| --- | --- | --- | --- |
| 0. Design | `design.md`, `refusals.csv` | Check source locations against the pinned tree, totals and quoted HTML. | The inventory and contracts precede further compiler changes. |
| 1. Shared input | `ParsedSources.cs`, `Syntax/SyntaxTree.cs`, `TypeScriptCompiler.cs` | Per-file parsing and binding exercised by existing `AstAndBinderTests`, `LexerTests` and multifile tests. Add recovery coverage in stage 3. | One parse/bind implementation, preserving spans, limits and the order of files. |
| 2. Typed gate | `Lowering/ProfiledProject.cs`, `Lowering/Lowerer.cs`, `TypeScriptCompiler.cs`, `UnionsAndNarrowingTests.cs` | Adapt the direct lowering fixture. Run it and `TypeScriptProgramCompilerTests`. Check the entry point shape in the pipeline tests. | Only a private-constructor profile result enters lowering. No file or project overload remains. |
| 3. Syntax recovery | `grammar/TypeScript.ebnf`, `Syntax/*`, `Ast/AstBuilder*.cs`, `Ast/Kind.cs`, `Checking/Checker.*.cs`, `Profiling/Detectors/GrammarExclusions.cs`, `Projects/Project*.cs` | Add `ProfileSyntaxTests` and nested binding tests. Run `LexerTests`, `AstAndBinderTests`, `LoweringOverTheAstTests`. | Previously rejected forms survive parsing, children are checked, equivalent compile refusals retain their source spans, no image escapes. |
| 4. Diagnostic order | `TypeScriptCompiler.cs`, `TypeScriptCompiler.Extensions.cs`, `DiagnosticOrderTests.cs`, corpus `expected-diagnostics.txt` | Add ordering tests for projects and extension passes. Rerun `ExercismCorpusTests` and `HostProgramCorpusTests`. | Each snapshot uses input file order, ascending UTF-16 position, then original order at ties. Keep every previous refusal. |
| 5. Semantic queries | `TypeScriptAnalysis.cs`, `TypeScriptAnalysis.Symbols.cs`, `Library/ProfileLibrary.cs`, `ParsedSources.cs` | Add `TypeScriptAnalysisTests` for symbols, keys, aliases, libraries, errors, position queries and recovery. Rerun existing binder and program tests. | Analysis of refused syntax works. Edits preserve keys, custom libraries stay isolated, no module API is reachable. |
| 6. Profile rules | `Lowering/ProfileCheck*.cs`, `Lowering/CheckerTypes*.cs`, `Projects/RillUses*.cs`, `Projects/SourceInterfaceContracts*.cs`, `Lowering/ProfiledProject.cs`, shared predicates in `Lowerer.*.cs` | Add declaration, iteration, value, project and library capability tests and `FrontendPipelineTests`. Rerun generators, classes, collections, `SourceInterfaceTests`, project exports and both corpus suites. | Metadata and compilation find target violations before lowering. Both categories are distinguishable and positive controls still execute. |
| 7. Lowering invariants and drift | `TypeScriptCompiler.Observations.cs`, `TypeScriptCompiler.cs`, `Lowering/ProfiledProject.cs`, `Lowering/Lowerer*.cs`, `TypeScriptCorpus.cs`, `CompilationDriftGuard.cs` | Add `CompilationDriftTests.EveryCheckedInSourcePassesThroughTheGuard` and `ProgramCorpusTests.DriftGuardObservesEveryProgram`. Exercise the assembly fixture on inline test sources, generated projects, extensions, metadata and negative tests throughout the full suite. | Clean compilations lower. Rejected inputs stop. No image, late refusal or internal failure can escape detection, even in a negative test. Synthetic failures establish guard sensitivity. |
| 8. Index command | `src/csharp/tools/caldril-index/{IndexToolApplication,IndexToolApplication.Index,IndexWriter,Program}.cs`, `TypeScriptAnalysis*.cs`, `IndexFixture/`, `index-format.md` | Add `IndexCommandTests` including the golden project. Rerun `IndexToolApplicationTests` and `TypeScriptAnalysisTests`. | The command only analyzes, produces the documented bytes and preserves previous output on cancellation and limits. |
| 9. Delivery | `patches/*.patch` in caldril-system | Apply the series with `git am` to a detached checkout of the pin, compare trees and run the frontend suite. | The series reproduces the local branch. The committed superproject gitlink equals the original pin. |

Run the standalone drift check with `dotnet test tests/Caldril.TypeScript.Frontend.Tests --filter FullyQualifiedName~EveryCheckedInSourcePassesThroughTheGuard` from the compiler root.
It loads TypeScript manifests in order, including fixture references, compiles each project through the normal entry point, and then compiles remaining source files individually. This covers 388 projects and 1,001 TypeScript files at delivery. It requires no VM execution of the resulting programs. In a full suite run, the assembly fixture also observes all inline and generated compilations and the regular corpus tests check execution.

Export from the local compiler branch relative to `origin/main`. Commit only
the design and the resulting mail patches in the superproject.

### Index command stage

Build `src/csharp/tools/caldril-index/IndexToolApplication.Index.cs`, `IndexWriter.cs` and the
`IndexToolApplication.cs` dispatch. Pass Ctrl+C from `Program.cs`. Add reference
write information to `TypeScriptAnalysis.Symbols.cs` using the AST assignment
target. Read the explicit file list or a single project manifest, with an
optional replacement library list. Do not resolve imported projects or run
build hooks. Analyze once, write a temporary file, and publish only on success.

Run `IndexCommandTests` and existing `IndexToolApplicationTests`. Check a
multifile golden file, stable keys after insertions, repeated output bytes,
diagnostics and write flags, refusal-tolerant analysis, custom ambient types,
limits and cancellation. The compiler observer must see zero compilation passes
and the output directory must contain no module. See [the format](index-format.md).

## Working against the pinned native TypeScript source

The reference is [microsoft/TypeScript at 502a981](https://github.com/microsoft/TypeScript/tree/502a981024b79219b447ed5f376a529df50118e3),
as specified by `src/csharp/tools/TypeScriptGrammarCheck/reference-go/pinned.json`.
The Go parser supplies independent syntax results. The native `tsc` binary
supplies reference types and diagnostics during development.
The front end continues to use the generated RDPG parser and the C# binder and
checker. Analysis has no dependency on a Go installation, external language
server, package manager or project discovery.

### Implementation stages

| Stage | Code and tests | Acceptance |
| --- | --- | --- |
| RDPG scanning | `Rdpg.Runtime/Lexer.cs` and `Rdpg.Runtime.Tests/LexerTests.cs` | Resume at a token boundary without losing enclosing template state. A fresh scanner can select a mode at an absolute offset. Invalid modes, token kinds and backward jumps fail. |
| Parser and checked nodes | `grammar/TypeScript.ebnf`, `Syntax/{SyntaxTree,SlashContext,ContextualWords,TsxScanner,SyntaxChecks}.cs`, `Ast/AstBuilder*.cs`, `Binding/Binder.cs`, `Checking/Checker*.cs`, `TypeScriptAnalysis.cs` and `Lowering/Profile*.cs`. Run `ContextualGrammarTests`, `SlashContextTests`, `LoopAndArrowGrammarTests`, `ExtendsContinuationTests`, `JsxCheckerTests`, `ImportAnalysisTests` and existing parser, binder, profile, pipeline and analysis tests. | Preserve token offsets across lexical modes. Resolve references on new concrete nodes. Keep profile refusals at their source and compile representative in-profile loops through the VM. |
| Analysis recovery | `AnalysisRecovery.cs`, `ParsedSources.cs`, `TypeScriptAnalysis.cs`, `AnalysisRecoveryTests` and `FrontendPipelineTests` | Retain the original error, source offsets and queryable neighbors. Stop on cancellation or resource exhaustion. Only analysis can request recovery. |
| Index inputs | `ProjectManifestParser.cs`, `IndexToolApplication.Index.cs`, `IndexToolApplication.cs` and `IndexCommandTests` | The explicit-file and project routes index the same ordered inputs and reference spans. Analysis accepts declaration files, TSX and explicit module formats without changing compilation manifests or library selection. |

Use the source path to distinguish JSX elements from type assertions. JSX
names, attributes, spreads and children are available to the binder and
checker. Ambient `JSX` declarations control the element and attribute types.
Imports, import types, `import.meta`, module attributes, phases and class bases
such as `extends factory().Base` have ordinary AST children. The profile still
refuses dynamic imports, import types, attributes, phases, computed bases and
JSX. Every AST node produced by the adapter has a concrete upstream kind.

The analysis resolver searches only supplied files and ambient modules.
It supports extension substitution, separate `.mts` and `.cts` scopes and
default imports of explicit `export =` assignments. It merges supplied module
augmentations before checking the first source. A wildcard module can be
augmented for a particular specifier without adding its new exports to other
matching files. Node package discovery, synthesized CommonJS exports and
automatic JSX runtime loading remain outside the resolver. Recovery masks
the damaged region with whitespace and retries at most twice. A damaged
region can still hide later declarations. A recovered tree cannot enter
compilation.

### Comparing the binder input with the native AST

The comparison runs before binding changes flags, and before any Caldril-specific
representation is created. `AstBuilder.Build` adapts the RDPG concrete syntax
tree. The evidence is the ordered traversal of that AST using the same children
that the Go compiler visits with `ForEachChild`. The RDPG grammar's own
production tree has a different purpose and is kept for lexical checks.

`UpstreamTreeTests.EveryUnrecoveredTreeMatchesThePinnedParser` splits every
compiler, conformance and transpile fixture into its TypeScript virtual files.
Only a syntactic diagnostic from the pinned parser excludes a unit. Checker
errors, unsupported profile forms and a diagnostic produced only by Caldril do
not excuse a difference. The test checks every kind, parent, full start and
end, parser flags, identifier and literal values, operators, module keywords,
import phases, type-only markers and export-assignment forms. The comparison
preserves isolated surrogate code units. It does not test checker decisions,
emitted code, binder-created symbols or recovery trees.

At revision `502a981024b79219b447ed5f376a529df50118e3` the corpus contained
15,974 TypeScript units. The parser reported syntax errors in 802. All
1,418,672 nodes in the remaining 15,172 trees matched. These trees included
410 TSX units and 1,304 declaration files. A separate test,
`BundledDeclarationsMatchThePinnedParser`, compared all 116 bundled library
declarations and matched another 186,915 nodes.

The AST carries a tagged template and its type arguments, literal tokens and
substitution expressions through checking and lowering, and nothing rewrites
it. `TaggedCallPlan`, found by the tagged template's node, supplies the
implicit strings-array argument and the substitutions in order. Analysis
needs no plan.

Very long left-associated binary expressions build iteratively. A separate
depth guard protects recursive consumers in the public pipeline. Parsing a
deep tree does not imply that indexing or compilation can finish within the
resource limits.

See [the compiler's comparison instructions](../../../components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck/reference-go/README.md)
after applying the compiler patches.

### Comparing binder output with native TypeScript

The native binder runs on each file accepted by the parser at the same pin.
`UpstreamBindingTests` shares the syntax test's input selection, virtual
files and recovery rule. Both binders receive the same rooted virtual path.
An upstream binder error is an expected result to compare. The test includes
the file even if the checker would later reject it, and never runs a checker,
profile visitor or lowerer to manufacture a binding.

The comparison checks node flags, scope chains, local and export symbols,
ordered tables, merged declarations, value declarations, parents, private
names, module indicators, global exports and ambient module patterns.
First-use indices replace process-local allocation IDs. This also checks
whether two references share the same symbol. Separate graph traversal
checks control-flow attachments, edges, switch ranges, loops and joins.
Diagnostics include UTF-16 spans, codes, categories, text and related locations
before sorting, suppression or deduplication.

For every identifier the test runs the native and C# name resolvers in the
value, type and namespace spaces. It checks references with and without
globals, referenced declarations, import aliases and export containers. A
script contributes its own globals. Each source is bound in isolation, so
this comparison does not cover cross-file resolution, checker alias targets,
program-wide merges or inferred types.

| Input at `502a981` | Bound files | Identifier sites | Reachable symbols including resolver results | Flow nodes | Binder diagnostics |
| --- | ---: | ---: | ---: | ---: | ---: |
| Compiler, conformance and transpile | 15,172 | 405,696 | 272,523 | 156,774 | 1,303 |
| Bundled library declarations | 116 | 61,901 | 43,129 | 8,720 | 0 |

The run at this pin found **zero differences in 15,288 files**. It compared
1,605,587 AST nodes, 315,652 reachable symbols, 467,597 identifier sites,
165,494 flow nodes and 1,303 raw diagnostics. The native parser reported
syntax errors in 802 other test inputs. No such input counts as a match.

The binder handles long binary chains iteratively, including the 6,452 binary
nodes in `binderBinaryExpressionStress.ts`. The public pipeline still protects
recursive checker and indexing work with its existing nesting budget.

Analysis uses the pinned control-flow rules. Compilation keeps the later
upstream safety fix `982f62e` for a falsy, non-nullish left operand of
`??` or `??=`. A bound file cannot be reused with different settings.
Caldril's closure and class creation points are stored separately from native
flow attachments. When a default export reads a property, compilation stores
the result once so a getter cannot execute again on each import use. The
analysis binder retains the TypeScript alias. Function properties introduced
by assignments are visible to analysis and still refused by the profile.

### Comparing checked programs with native TypeScript

The [checker comparison](checker-comparison.md) takes the full pinned
fixture set through both checkers. It measures codes and source ranges,
inferred types at the native baseline sites, symbols including alias
targets and every declaration, selected overloads and instantiated
signatures. Parsing and binding a file successfully does not establish
that its types or resolutions match.

The test host runs independently of the compilation path. It uses virtual
project inputs and the exact libraries selected for each fixture. It has
no lowering step. Caldril compilation retains the required profile check
and the manifest-based resolver.

### Earlier focused comparisons

Build `tsoracle` with the script under `reference-go/tsoracle` and a checkout at
the exact pin. Compare its UTF-16 node ends with the front end after
`SyntaxParser.Parse`, `SyntaxChecks.Check` and `AstBuilder.Build`. The comparison
tracks calls, arrows, await and yield expressions, regular expression literals,
JSX elements, self-closing elements and fragments, for-of statements and
variable declarations in traversal order. This earlier check also flagged
opaque nodes before the adapter stopped producing them.

* Of the 61 syntax rejections recorded in `expected-upstream.json`, the first
  pass parsed 28 through the adapter with matching selected nodes. The
  follow-up below examined the remaining 33 source units individually.
* The seven previously differing structural cases and nine additional
  controls agree on the selected nodes and end offsets. This comparison
  does not check every AST field.
* All 100 single-unit TSX examples in the focused sample parsed and agreed
  on those nodes and offsets. Select top-level `*.tsx` files in the pinned
  `tests/cases/conformance/jsx` and `tests/cases/compiler` directories with
  a corresponding plain `.types` baseline and no plain `.errors.txt` baseline.
  Skip multiple-file tests and tests that rename the unit to another source
  mode. Remove harness directive lines before passing the same text to both
  parsers. This test includes comments inside JSX tags and fragment delimiters.
* A browser index using 57 explicitly supplied declaration files from the
  pin, including the DOM and ES libraries through ES2022, produced no
  diagnostics for `document.createElement('input')` and a string assignment
  to its value. The result type was `HTMLInputElement`.

The full differential gate uses the generic RDPG inspector. It excludes
TSX and does not run the front end's contextual scanner. Its recorded
baseline is unchanged. The focused checks establish neither complete
grammar coverage nor equivalence to the native checker.

### Source-unit audit and checker parity

The [33-unit audit](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/syntax-audit.csv) names the test, source unit, reference
error baseline, diagnostic codes on that unit, offending construct and the
stage where Caldril reports an error. Match the harness file name inside each
baseline, including configuration-specific baselines. A diagnostic in a
neighboring file says nothing about the unit under review.

All 33 units have errors in their own upstream test context. Some of those
errors are reported only by the native checker. At the time of the audit,
two units gained support for parsing their ambient module bodies. The checker reports TS1070 on `public`
and TS1558 on `readonly` in the attribute type. Using the same libraries,
`caldril-index index` and native `tsc` agreed on file, code, start and message for
all three diagnostics in `importAttributeTypeReadonly.ts`. The original
focused count was 30 of 61. The complete comparison above supersedes that
count. Every unit with a clean native parse now has a matching tree, even
when the checker later reports errors.

Prioritize recovery differences when they change the
primary diagnostic, hide valid declarations or produce misleading follow-on
errors. The sequence of recovery steps is an implementation detail.

| Area | Implementation and focused tests | Behavior to preserve |
| --- | --- | --- |
| Predicates and attribute declarations | `grammar/TypeScript.ebnf`, `AstBuilder*.cs`, `Checker.ImportAttributeTypes.cs`, `PredicateGrammarTests`, `ModuleAttributeTypeTests` | Bind contextual script parameter names, respect line breaks in predicate lookahead and allow all type-literal member separators in ambient attributes. Keep Caldril's reserved-name and attribute refusals. |
| Generic values | `Checker.InstantiationExpressions.cs`, `GrammarChecks.cs`, `TypePrinter.cs`, `InstantiationExpressionTests`, `ShadowedTypeParameterTests` | Select call and construct overloads, check constraints, preserve members and show query arguments and scoped parameter names. Retain punctuation spans on errors. |
| Module checking | `Checker.{Imports,Modules,ImportPhases,PatternModules,TypeOnlyAliases}.cs`, `ModuleAliasAnalysisTests`, `PatternModuleTests`, `ImportPhaseTests` | Follow internal and external assignment aliases, distinguish type-only chains and report cycles. Merge equal ambient attribute types, choose the most specific matching pattern and bind source imports to `AbstractModuleSource`. |
| JSX | `Checker.Jsx.cs`, `Checker.Contextual.cs`, `Checker.Expressions.cs`, `JsxParityTests`, `JsxContextualTypingTests` | Infer callbacks from the candidate props of a generic component. Count children as JSX does when assigning tuple positions. Resolve tags and diagnose overwritten attributes. |
| Module augmentations | `TypeScriptAnalysis*.cs`, `Checker.ModuleAugmentations.cs`, `Checker.PatternModules.cs`, `ModuleAugmentationTests` | Merge reopening declarations independently of input order. Follow star exports to their original symbols. Give references the merged declaration identity. |
| Standard decorators | `AstBuilder.Decorators.cs`, `Checker.Decorators.cs`, `Checker.Calls.cs`, `DecoratorCheckerTests` | Infer target and context from the class, field, method or accessor. Preserve the receiver of a decorator method and the outer private names visible to a class decorator. Check the replacement value. |
| Custom instance checks | `Checker.BinaryExpressions.cs`, `Checker.Calls.cs`, `TypePrinter.cs`, `HasInstanceTests`, `ShadowedTypeParameterTests` | Resolve the supplied `Symbol.hasInstance` overload, infer its receiver and use its predicate for narrowing. Retain written conditional types when they still describe that predicate. |
| Class mixins | `Checker.CallResolution.cs`, `Checker.Classes.cs`, `Checker.DeclaredTypes.cs`, `MixinCheckerTests` | Preserve the underlying generic constructor and check protected and private constructor access through intersections. |
| Library semantics | `Checker.BinaryExpressions.cs`, `Checker.Flow.cs`, `Checker.Regex.cs`, `AnalysisLibrarySemanticsTests` | Analysis uses the declared regex overloads and array predicate. Date concatenation follows TypeScript. Compilation keeps the explicit date conversion requirement, regex capture checks and runtime array narrowing. |
| Static initialization | `Checker.Classes.cs`, `Checker.NameResolution.cs`, `StaticBlockFlowTests` | For a read in a static field initializer, check definite assignment at the exit of earlier static blocks in the same class. Keep TS2729 for a later or partial assignment. Caldril still requires a field initializer. |
| Explicit resource management | `Checker.Using.cs`, `Checker.Declarations.cs`, `GrammarChecks.cs`, `ResourceManagementAnalysisTests` | Check initializer types against the selected library's disposable protocols and validate where declarations can occur. A synchronous resource also works with `await using`. |
| Export assignments | `Checker.{Expressions,Imports,Modules}.cs`, `TypeScriptAnalysis.Symbols.cs`, `ExternalModuleMemberTests` | Resolve an exported identifier at its use site. Look up a named import on the assigned value and any supplemental type on the module. A constructor and a same-named interface retain separate declaration keys across imports. |
| Destructured signatures | `AstBuilder.cs`, `Node.cs`, `TypePrinter.cs`, `BindingPatternDisplayTests` | Preserve trailing commas in nested object and array patterns when printing parameter types. |

Standalone `id<string>` previously reached an unsupported case in lowering.
It now reports `NotBuiltYet` during the profile pass. Explicit type arguments
on ordinary calls and heritage clauses keep their previous behavior. None
of the added analysis paths can produce a module.

The focused comparison in `reference-go/check-analysis.mjs` invokes the
pinned native compiler and `caldril-index index` with the same library files.
It matched 28 inferred types and all 27 diagnostic codes and UTF-16 starts
across 27 files with the ES2022 and ESNext.Disposable libraries. The command
and compiler options are in the adjacent README. One regression involved
`text.match(/a/g)?.index`. Analysis replaced the declared match result with
Caldril's `string[]` and reported TS2551. It now infers `number | undefined`
with these libraries. The bundled Caldril declarations remain the default.
If a replacement library omits a disposable protocol, analysis skips checks
that require it. It does not load missing declarations from the filesystem.

For a second, narrower comparison use the pinned `tsc/testdata` reference
baselines. Run from the system root with `TS` pointing at the TypeScript
checkout and `W` at an existing temporary directory. Read the two reports
and their per-file records. The test thresholds alone can miss differences.

```sh
RILL_TS_UPSTREAM="$TS" \
RILL_TS_TYPES_CASE=nstantiationExpression RILL_TS_ERRORS_CASE=nstantiationExpression \
RILL_TS_TYPES_SAMPLE=12 RILL_TS_ERRORS_SAMPLE=12 \
RILL_TS_TYPES_REPORT="$W/types.txt" RILL_TS_ERRORS_REPORT="$W/errors.txt" \
dotnet test components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests --no-build \
  --filter 'FullyQualifiedName~Checking.TypeBaselineTests.TheCheckerAgrees|FullyQualifiedName~Checking.ErrorBaselineTests.TheCheckerAgrees'
```

Ten of the 12 instantiation-expression fixtures reached checking. They
matched all 461 type records and all 29 diagnostics with no extras.
`optionalChainWithInstantiationExpression1.ts` and
`instantiationExpressionErrors.ts` both contain invalid property access
directly after an instantiation, such as `f<number>.g`. Caldril stops at the
dot. Both fixtures are excluded from those record totals.

For the standard-decorator comparison set both case filters to
`esDecorators` and the sample sizes to 16. The ten eligible fixtures
matched all 463 type records and five diagnostics. Eight of the fixtures
have no expected errors. The earlier implementation reported 42 extra
implicit-parameter errors and omitted the types of 31 parenthesized
decorator expressions. The checker now retains those expressions and
uses the selected libraries' decorator protocols. This covers the standard
semantics at the pin. Legacy decorator metadata and emit are outside this
analysis API. Caldril still refuses decorators and JSX before lowering.

Setting both filters to `SymbolHasInstance` selects two eligible fixtures
at the pin. Both reached checking. All 724 type records and 20 diagnostics
matched with no extras. These counts refer to the configurations selected
by the baseline adapter. A separate comparison of 30 mixin and constructor
examples against the same native compiler found 17 clean files and 52 errors
in the remaining files. All 52 matched by file, line, column and code. The
index runs used two batches to stay within the 50-error diagnostic limit.

For control flow, set both case filters to `controlFlow` and both sample
sizes to 16. All 16 files reached checking. The 2,246 type records and 41
diagnostics matched with no extras. The two earlier type differences were
a missing function type on a default export and a dropped trailing comma
in an object binding pattern.

With `typePredicate` and the same sample sizes, 15 files reached checking
and matched all 347 type records and ten diagnostics.
`typePredicateOnVariableDeclaration02.ts` contains the invalid declaration
`var y: z is number;`. Caldril stops at `is` and the native parser recovers.
This file is excluded from those totals.

### Reproducing the branch from the system checkout

Both submodule pins remain unchanged. From a fresh, initialized checkout at
the pins, apply the RDPG patches first. The compiler's scanner uses the
two runtime APIs introduced in that series.

```sh
series="$PWD/engineering/typescript-evolution/frontend-pipeline"
git -C components/caldril-rdpg switch -c frontend-pipeline
git -C components/caldril-rdpg am "$series"/rdpg-patches/*.patch
git -C components/caldril-compiler switch -c frontend-pipeline
git -C components/caldril-compiler am "$series"/patches/*.patch
```
