# Measuring TypeScript checker parity

The pin is microsoft/TypeScript `502a981024b79219b447ed5f376a529df50118e3`.
The compiler, conformance and transpile suites contain 13,212 TypeScript
and TSX fixtures. A fixture can describe several files and multiple sets of
options. The comparison treats each configuration as a separate program.

The [latest per-error replay](#generic-inference-and-augmentation-imports)
confirmed 1,004 single-error programs. Of 928 measured, **two still
emit modules** under §6. Another 76 hit limits and 335 sites lack a
witness. Smaller variants exposed **36 additional unsafe modules**
that now stop in checking. The related probes still have 12 §6 modules.
All 192 standing negative controls stop before lowering. The
[continuation guide](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md) records how to replay each set.

The [focused replay](#focused-checker-replay) reduced differences from
28,505 to 24,110 on 1,906 fixtures. Two reduced programs that used to
produce modules now fail in the checker. The [display comparison](#what-counts-as-the-same-information)
counts equivalent forms separately. It also identifies 21 additional
matches in the saved full replay.

The [full replay](#full-corpus-replay) matched **614,001 of 638,280
published type rows (96.20%)**, up from 94.81%. All 5,986 native-clean
TypeScript configurations stayed free of extra errors. The
[compilation check](#full-safety-sweep) uses Caldril’s settings for both
compilers. Its population is independent of the original fixture results.

Under the fixed settings, **none of the 7,936 native-rejected upstream
source sets reached lowering or produced a module**. The separate
[local sample](policy-review.md#eight-exercism-modules-rejected-by-the-pin)
has **eight Exercism modules rejected by native**. Seven use regular
expression refinements and one uses the generic array rule. We retain
both §6 rules and all eight failures in the raw measurement.

## What the two type percentages measure

| Comparison | Exact rows | Published rows | Rate |
| --- | ---: | ---: | ---: |
| Native baseline walker against TypeScript’s own published output | 638,280 | 638,280 | 100.00% |
| Caldril checker at `bf556dfb` | 605,125 | 638,280 | 94.81% |
| Caldril checker in the full replay | 614,001 | 638,280 | 96.20% |

The first row audits the measurement. The earlier **637,857** was the
number of rows the native walker reproduced before retrying seven
fixtures. With a 600-second limit per fixture, all seven completed.
The last, `crossProductUnionIntersectionRepeatedPropDeclarationsNoOOM1.ts`,
accounted for 216 rows. The audit reproduced all 13,386 published
`.types` files, including the virtual file, line, expression, traversal
order and printed type. [The reference inventory](accepted-differences.md)
records retries and limits outside the published rows.

The full replay added **8,876 exact matches**. The 11,922 differing
displays and 12,357 missing rows both count against Caldril. All missing
rows are in mixed input (4,309) or syntax recovery (8,048). The 479
extra rows add nothing to the numerator.

The published denominator contains repeated sections and historical
copies. Twenty-three older files are byte-identical to a current variant.
Two contain only unchanged subsets of the newer source and type rows.
Those 964 historical rows and 28 rows replayed for repeated virtual files
contribute to the published count. They do not imply independent queries.

## Diagnostic differences by direction

The measurements from here through the import and generator replay
document earlier checkpoints. See the [full replay](#full-corpus-replay)
for the current full-corpus comparison.

| Program group | Configurations | Native errors missing in Caldril | Configurations with omissions | Caldril silent | Extra Caldril errors | Configurations with extras | Unmeasured |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| TypeScript with semantic or global errors | 6,193 | 2,745 | 787 | 404 | 660 | 214 | 0 |
| Clean TypeScript | 5,986 | 0 | 0 | 0 | 117 | 64 | 0 |
| Configuration errors | 1,689 | 597 | 149 | 98 | 94 | 31 | 0 |
| Mixed-language inputs | 1,191 | 1,314 | 472 | 158 | 2,738 | 677 | 1 |
| Syntax recovery | 800 | 1,794 | 360 | 6 | 693 | 158 | 31 |

A **missing** native error is a safety candidate. The most important
subset is the 404 TypeScript configurations where Caldril reported no
checker or syntax error at all. In 383 others Caldril had already found
an error. The preliminary replay of the partially diagnosed cases found no
image. The reference corrections changed the candidate inventory, so the
standing result below uses the verified silent set only.

An **extra** error on clean TypeScript blocks valid code. The
117 extra errors affected 64 configurations. These numbers concern
semantic and global diagnostics. Syntax recovery is measured separately.

A match requires the same code, file, UTF-16 range and multiplicity.
A changed span or code contributes once in each direction. Among the
2,745 omissions on negative TypeScript cases, 48 pair with the same
code elsewhere in the file, 359 with another code at the same span and
2,338 remain unpaired. Pairing helps triage and cannot change the score.
The table excludes incomplete observations. The raw counts below keep
missing probes as discrepancies. The native harness also recorded
26 unavailable configuration entries and 11 fixture-level failures.

## Standing compilation safety check

**Native tsc rejects the program, and Caldril produced a module — 0.
Target — 0.** At `06d507ad`, no native rejection reached lowering
in the two focused replays or the seven reduced programs.

| Inputs | Tested | Native rejected under Caldril settings | Checker rejection | Profile refusal | Limit | Reached lowering | Produced a module |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Previously silent configurations | 404 | 321 | 72 | 244 | 5 | 0 | 0 |
| All negative TypeScript configurations in the valid TypeScript replay | 210 | 179 | 45 | 128 | 6 | 0 | 0 |
| Distinct upstream projects across both replays | 380 | 316 | 70 | 238 | 8 | 0 | 0 |
| Reduced programs | 7 | 7 | 7 | 0 | 0 | 0 | 0 |

The five outcome columns count only native rejections. The first two
rows overlap by 95 configurations. The third row deduplicates by the
hash of the source files and entry point. The seven reduced programs
are additional inputs. Of the 323 distinct native rejections, eight
stopped at a resource limit. They show that no module came out, and
provide no evidence of a correct checker diagnostic.

### Errors hidden by other refusals

At `a0e35c70` the complete upstream projects in the focused replay met
the zero-module target. Testing smaller declarations separately exposed
six unsafe images. A numeric enum member name, two non-finite constant
initializers and three forward references all compiled. A self-referencing
getter reached lowering and failed internally. These seven cases now
produce the native diagnostic at the same UTF-16 range and stop before
lowering. The [case list](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/safety-reductions.csv) gives the exact inputs,
codes and before and after outcomes.

The checker validates enum members even in unused declarations. Compilation
now retains those errors from the complete file check. Getter cycles
report TS7023 at the property name. The existing profile advice for named
recursive functions is unchanged. Each reduced program is a negative
`CompileProject` test under profile §1 rule 4 and runs with the native
reference in every standing safety check.

The two negative configurations of `instantiationStackLimitCheckOrder.ts`,
two of `mappedTypeConstraintErrorsCheckOrder.ts`, and one each of
`recursiveConditionalTypes.ts` and `stringMappingOverPatternLiterals.ts`
hit limits in the 210-case replay. The table below details the original
404-case cohort. Its outcome counts were unchanged on recheck.

### Previously silent configurations

The safety replay covers the 404 silent configurations from the
full-corpus checkpoint, representing 311 distinct compilation inputs.
This is a focused result. It cannot establish safety for all possible
TypeScript programs or even all native-negative configurations.

The safety probe runs native TypeScript **again** on the same project
sources under Caldril’s compiler settings. The original fixture’s error
codes, target, module format, library selection and editor order do not
decide the safety result. No code or fixture exemptions apply.
The independent Caldril process calls the public `CompileProject` API.
It receives source files and an entry point. No result from analysis
can enter lowering. Candidate module images stay in memory and are
never run or saved by the comparison.

| Native result under Caldril settings | Configurations | Caldril produced a module | Lowering without an image | Checker rejection | Profile refusal | Limit |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Rejected | 321 | 0 | 0 | 72 | 244 | 5 |
| Accepted | 83 | 19 | 0 | 7 | 54 | 3 |

A profile refusal can prevent an unsafe image while leaving the checker
gap intact. A resource limit prevents an image but cannot demonstrate a
correct checker rejection. The five native-negative limits affected
`jsxIssuesErrorWhenTagExpectsTooManyArguments.tsx`,
`spreadInvalidArgumentType.ts`, `tsxResolveExternalModuleExportsTypes.ts`
and two configurations of `nodeModulesConditionalPackageExports.ts`.
Native accepted the three other limited configurations in
`flowLoopDepthCheckOrder.ts`, `instantiationCountSharedCheckOrder.ts`
and `relationTruncatedCacheCheckOrder.ts`.

### The original 26 images and four lowering failures

[The case list](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/safety-replay.csv) records both native decisions and the
current compilation result. The original replay paired compiler outputs
with fixture settings, before there was a second native invocation.

| Original result | Native still rejects | Native now accepts |
| --- | ---: | ---: |
| 26 module images | 8 | 18 |
| 4 internal errors in lowering | 3 | 1 |

All 11 confirmed cases now stop on checker diagnostics before lowering.
All 19 configurations that native accepts under the shared settings
produced modules.

The negative public compilation tests cite [profile §1, rule 4](../phase-3/03-profile.html).
They require a null image and a diagnostic even in unused declarations.

| Cases | Diagnostics | Regression coverage |
| --- | --- | --- |
| Circular generic and tuple arguments, recursive mapped properties | TS4109, TS4110, TS2615 | `CircularTypeArgumentTests`, `UnusedDeclarationSafetyTests` |
| Empty type parameter lists in classes and constructors, enum shifts | TS1098, TS6807 | `TypeParameterAndShiftTests` |
| Misspelled type exports and non-local exports | TS2552, TS2661 | `ExportAndInitializerSafetyTests`, `ExportDeclarationSafetyTests` |
| Yield outside the current generator | TS1163 | `SuspensionGrammarTests` |

The checker records failed circular resolutions independently of whether
a diagnostic was published. On entry to lowering, and during later lazy
type queries, such a failure is an internal compiler error naming the
construct. `CircularTypeGuardTests` exercises that path with diagnostic
publication suppressed, including TS2456, and checks legal recursion.

The 18 remaining images come from programs that native accepts under
Caldril’s settings. For example, `Object` collides with a generated name
under CommonJS but is legal here. The remaining lowering failure was
`modulePreserveTopLevelAwait1.ts`. Native accepts it under Caldril’s target.
A fresh `[]` used directly as a loop source now uses the existing storage
for an empty tuple. Normal loop and task ordering apply. The rule requiring
an annotation for an untyped empty array binding is unchanged.

### Which settings the second native run uses

`CompilerOptions.Profile` is the single source of project settings.
The safety worker reads it and supplies its effective TypeScript options
to the pinned Go compiler. Project files are modules, including user
declaration files. The target is ES2026, the module kind is ESNext,
standard class fields and strict checking are enabled, and explicit
overrides are required. The worker passes the actual text of
`ProfileLibrary.Instance.File`. Native does no emission, permits explicit
TypeScript extensions and uses no additional default declarations.
Caldril-specific assignability and dictionary checks stay in Caldril.

The worker checks every project file. A diagnostic in the system library
is reported separately, as the compiler uses that library for lookup.
The original library produced TS2430 on `IterableIterator`, `Generator`
and `AsyncIterableIterator`. The earlier wider replay also reported
TS2451 under the old reference host. The [library and host corrections](#library-and-declaration-files)
describe how both were resolved. Global diagnostics
and all user declaration diagnostics still count. The reference uses a
virtual file system and does not model linked Caldril module contracts.
No checked result from the index command participates in this check.

## Direct checker queries

| Metric | Matched | Native observations | Different | Missing | Extra |
| --- | ---: | ---: | ---: | ---: | ---: |
| Semantic and global diagnostics | 35,677 | 42,286 | — | 6,609 | 4,304 |
| Type displays | 990,881 | 1,043,317 | 38,079 | 14,357 | 610 |
| Symbols and alias targets | 1,247,904 | 1,259,384 | 1,917 | 9,563 | 184 |
| Selected overloads | 35,813 | 36,724 | 318 | 593 | 24 |
| Instantiated signatures | 34,354 | 36,724 | 1,777 | 593 | 24 |
| Syntax recovery diagnostics | 337 | 3,626 | — | 3,289 | 3,975 |

There were 11,791 exact configurations across 15,885 configuration
entries. The 86,288 differences include status failures. Direct queries
also cover support files such as React declarations and additional
configurations with no published baseline. They use raw display paths.
A type display change alone does not establish different assignability.

Node identity uses file, raw UTF-16 start, exclusive end, syntax kind
and occurrence ordinal. Symbols include their names and ordered
declaration locations, including the target of an alias. Overloads use
the selected declaration. Instantiations include the printed signature
and ordered type arguments, even arguments absent from the return type.
A missing probe, timeout or unavailable reference cannot count as a match.

## Changes between measurements

| Whole-corpus metric | Initial capture | First checker ports |
| --- | ---: | ---: |
| Exact configurations | 10,461 | 11,791 |
| Total discrepancies | 137,425 | 86,288 |
| Exact published type rows | 593,720 | 605,125 |
| Missing diagnostics in TypeScript programs with errors | 3,888 | 2,745 |
| Silent TypeScript configurations | 586 | 404 |
| Extra diagnostics in clean TypeScript programs | 1,427 | 117 |

Both runs use the same verified native captures. The ports cover
decorators, lookup of symbols and aliases, JSX, library features,
control flow, imported types and instantiated signatures. The
site-level comparison also found new discrepancies, including 630
diagnostic occurrences, 649 type displays, 286 symbols and two
signatures. A smaller total alone cannot establish absence of regressions.

A later focused run at `9d489227` covered 547 fixtures and 838
configurations. It included known errors, target-sensitive constructs
and valid controls. Across the same inputs before and after these
changes, exact configurations rose from 267 to 397 and discrepancies
fell from 7,487 to 2,701. The number of clean configurations with extra
errors fell from 64 to 22. The follow-up cleared 228 diagnostic
differences and introduced none. It introduced six type-display
differences, two each in circular defaults and HTML declaration
imports, and one each in circular accessor annotations and reserved
module import names. These results describe a selected subset.

## Valid TypeScript replay

The comparison from `a0e35c70` to `06d507ad` used the same 306 fixtures,
439 configurations and pinned native captures on both sides. The selection
includes all 22 native-clean configurations that still had extra checker
errors in the previous focused run. It adds related cases, negative
controls and the original safety cohort. It does not estimate a new
whole-corpus match rate.

| Measure | Before | After |
| --- | ---: | ---: |
| Exact configurations out of 439 | 234 | 335 |
| Differences across all groups | 2,483 | 1,205 |
| Extra errors in 171 native-clean TypeScript configurations | 47 | 0 |
| Native errors missing in 210 negative TypeScript configurations | 167 | 74 |
| Negative TypeScript configurations with at least one omission | 83 | 43 |
| Negative TypeScript configurations with no Caldril error | 65 | 28 |
| Extra errors in negative TypeScript configurations | 19 | 7 |

The two diagnostic directions are measured with the fixture options.
The second native run used for module safety is reported separately.
Each of the following rows covers the 171 native-clean configurations
only.

| Query | Native observations | Exact before | Exact after |
| --- | ---: | ---: | ---: |
| Published type rows | 8,979 | 8,351 | 8,903 |
| Direct type queries | 39,589 | 38,552 | 39,512 |
| Symbols and alias targets | 81,147 | 81,140 | 81,147 |
| Selected overload declarations | 907 | 896 | 907 |
| Instantiated signatures | 907 | 810 | 901 |

All 171 pass the diagnostic comparison. Of these, 143 match on every
metric. The remaining six signature differences are in
`pipeCallbackInferenceCheckOrder.ts`. The 77 direct type differences
include module names in JSX declarations, type aliases and generic
signatures. Direct type queries include supporting declarations outside
published type baselines.

Across all groups, the replay cleared 164 diagnostic differences,
986 type differences, 18 symbol differences, 11 overload differences
and 99 signature differences. No previously matching site became a
difference. Ten previously different signatures changed and still
differ. The [remaining differences](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/valid-replay-gaps.csv) group all
1,205 observations by fixture, metric, reason and diagnostic code where
applicable. Counts of occurrences add up across rows. The same project
can appear on several rows. One malformed virtual file in
`importCallExpressionIncorrect1.ts` still fails during syntax recovery.

The checker can now use declared properties while instantiating a base,
resolve sibling defaults in binding patterns and preserve constraints on
conditional inferences. Other changes cover JSX children and fragments,
dynamic import arguments, documentation links, ambient exports, Unicode
string mappings and names used in imported signatures. The test host
issues signature help, hover and inlay hint queries for editor-first
tests. It does not reproduce the entire language service.

## Where compilation stops

The focused replay from `06d507ad` to `88ff838f` used 389 fixtures
and 550 configurations. It combined the previous 306 fixtures with 83
controls for imports, aliases, enums and type displays. The full-corpus
checkpoint above is unchanged.

### Analysis under fixture options

| Measure | Before | After |
| --- | ---: | ---: |
| Exact configurations out of 550 | 352 | 464 |
| Differences across all groups | 1,884 | 1,321 |
| Exact native-clean TypeScript configurations out of 200 | 152 | 191 |
| Extra errors in those 200 configurations | 0 | 0 |
| Exact direct type queries out of 44,993 in those 200 | 44,657 | 44,977 |
| Exact published type rows out of 10,050 in those 200 | 9,775 | 10,035 |
| Native errors missing in 275 negative TypeScript configurations | 200 | 42 |
| Negative configurations with a missed error | 101 | 28 |
| Negative configurations with no Caldril errors | 56 | 14 |
| Extra errors in negative configurations | 7 | 7 |

All 92,785 symbol queries, 1,009 overload selections and 1,009
instantiated signatures matched on the native-clean TypeScript inputs.
Across all groups, the changes cleared 193 diagnostic differences,
361 type differences and nine signature differences. Ten type displays
changed and still differ. No new differences appeared. The
[remaining observations](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/scope-replay-gaps.csv) include mixed-language
projects and syntax recovery.

The comparison host uses the fixtures' options. The public index path
uses strict checking with module kind Preserve and no emit. A direct
`caldril-index index` check of `const enum E { A } type T = typeof E.A;` previously
wrote 12 records and no diagnostic. It now retains those records and
adds TS2475 on the second `E`, at UTF-16 offsets [35, 36).

### Compilation under Caldril settings

The standing probe runs native TypeScript again with the fixed compiler
settings and library described above. It includes all 522 TypeScript-only
configurations without syntax errors, including 200 clean and 47 with
configuration diagnostics under the original options. The other 28
configurations comprise 18 mixed-language inputs and ten recovery cases.
The 522 correspond to 341 distinct inputs after grouping identical ordered
paths, source texts and entry points. Native rejected 321 configurations
representing 227 distinct inputs.

**Native tsc rejects the program, and Caldril produced a module** — **0**,
target **0**. None of those 227 inputs reached lowering. On all 341
inputs, zero observed raw errors reached lowering. The same 30 distinct
native-accepted inputs emitted modules in both builds.

The [stage breakdown](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/scope-stages.csv) compares each native error
with the binder and checker diagnostics captured before profile reporting.
A match needs the file, code and both UTF-16 offsets. The raw observation
excludes project resolution, additional checks in the compiler driver and
the profile. The public result can combine multiple errors into a single
diagnostic or include a remedy as a note.

| Raw binder and checker result on native rejections | Distinct inputs |
| --- | ---: |
| Every native error matched, possibly with extras | 121 |
| At least one error, with one or more native errors missing | 66 |
| No errors | 37 |
| Check did not finish | 3 |

Among the 37 silent inputs, 15 had a top-level TS code in the public
result. Only two reproduced every native error exactly, one reproduced
some and 12 matched none. Ten had only profile refusals, six had profile
refusals plus other diagnostics, and six had other errors alone.
Among the 114 native acceptances, 109 had clean raw checks, four had
extra errors and one lacked a completed check. In total 27 inputs hit
limits, four before the raw observation and 23 afterwards. An incomplete
result establishes no diagnostic match.

A separate replay of the 404 historically silent configurations covered
311 distinct inputs. Native rejected 249, including 138 with no raw
Caldril errors. None reached lowering. Seven inputs hit limits. This cohort
overlaps the focused run and its counts are separate.

### Removing errors that mask other errors

The [19 permanent regressions](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/scope-reductions.csv) isolate known
failures of profile §1 rule 4. The previous build produced 12 modules
despite native rejection, even though it produced zero in the larger
upstream programs. The current build produced **zero**. All 19 now
report the expected TS code and span before lowering. Full-file
checking no longer needs an allowlist of diagnostic codes to block
compilation.

The [bounded reduction](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/scope-isolation.csv) targeted 519 distinct
missing diagnostics in 103 inputs. It blanked unrelated lines while
preserving all file names, line breaks and UTF-16 offsets. It tried at
most four changes per target and accepted a candidate only when native
reported the target as its sole project error. In 1,208 attempts it
isolated 283 targets. None reached lowering. Caldril's raw check still
missed all 283 targeted errors, with 281 completely silent. Of the
283 public results, 207 reproduced the target, 16 had other TS errors
and 60 had no top-level TS code.

The remaining **236 targets are unresolved**. Two hundred exhausted
the attempt budget, 26 had no successful reduction, and ten global
TS2318 errors had no source span. There were no timeouts or inconclusive
worker results on the isolated inputs. Zero modules in this sample
does not establish safety for the unresolved cases.

The measured build preceded a final change removing duplicate TS2322
diagnostics on declarations already diagnosed at the initializer.
Rechecking all 26 distinct affected inputs across both compilation
cohorts changed the public diagnostic list in seven. Raw errors,
public coverage categories, compilation outcomes and entry into
lowering were unchanged. No isolated candidate reported TS2322 in
Caldril's raw or public output. The final build passed 174 focused tests.

### When upstream produces the error

The [pinned checker](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L2278-L2307)
walks the statements, checks deferred nodes, checks module exports
and runs deferred diagnostic callbacks before it marks the file checked.
Some diagnostics can therefore appear after the first walk. They still
belong to semantic checking. Caldril mirrors that order in
`Checking/Checker.SourceFile.cs`.

An observational Go overlay recorded the call stack when the native
checker added a file diagnostic. The [origin table](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/scope-origins.csv)
joins those stacks to the reported file, code and both UTF-16 offsets.
It classifies by the outer step in `checkSourceFile`, so checking a
nested module during the statement walk counts as part of that walk.
A diagnostic reached from more than one step is counted once. The 413
traced requests covered the 103 original programs with misses, 283
isolated variants, 19 regressions and eight controls. Every result
matched its uninstrumented reference. A second replay reproduced the
same stacks.

| Native origin for the 519 missing diagnostics in the original programs | Sites |
| --- | ---: |
| Checker initialization while merging module augmentations | 64 |
| Initial statement walk only | 342 |
| Deferred node checks only | 96 |
| Deferred diagnostic callbacks only | 5 |
| Both initial walk and deferred nodes | 2 |
| Global TS2318, no file to trace | 10 |

**101 of 519** were observed only after the initial walk. Of the 96
deferred node cases, 85 were TS17004 about JSX under Caldril's fixed
settings. All five callback cases were TS2339. These counts describe
a selected set of misses. They do not estimate how frequently TypeScript
defers errors in general or prove why Caldril missed any given error.

The 19 regression targets provide a separate safety check. Eighteen
were reported in the initial walk, including TS2475. The exception was
`export type { Y as X } from './dep.ts'; export const X = 2;` where
`dep.ts` exports interface `Y`. Native reported TS2323 during the
[final export check](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L5932-L5939).
The older compiler emitted a module. The new one reports TS2323 and
stops before lowering.

Of 240 isolated TS2307 cases, 207 had the same code and location in
Caldril's public result despite going unseen by the raw checker. The
other 33 had no top-level TS code and included a profile refusal.
For example, at that checkpoint compilation refused the import type
in `type T = typeof import("mb");` and indexing diagnosed the missing
module. The current checker reports TS2307 on both paths. These are distinct from errors triggered by declaration emit.

| Example | Native location in `tsc/internal/checker/checker.go` | What happens |
| --- | --- | --- |
| `type T = typeof E.A` for a const enum | [7792–7810](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L7792-L7810) | TS2475 on `E` during expression checking. The parent of `E` is a qualified name. In `(typeof E)["A"]`, `E` is the direct operand of a type query, which is allowed. |
| `const x = 1 as string` | [2609–2610](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L2609-L2610) | The checker revisits the assertion and reports TS2352. |
| `const obj = { a: 1 }; obj.missing` | [11622–11627](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L11622-L11627) | The lookup returns the error type immediately. A callback later reports TS2339, since printing the containing type too early can create a spurious cycle. |
| `export { default } from "./hi"` with a missing file | [15852](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L15852) | Native reports TS2307 during module lookup. Caldril's compile path can issue it even earlier in `Projects/ModuleResolution.cs`, before the raw checker observation. |
| An internal import alias conflicting with a variable | [7009–7016](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/checker/checker.go#L7009-L7016) | Native reports TS2440 in alias checking. In `duplicateVarAndImport2.ts`, only analysis detected it at the earlier checkpoint. Both paths now detect it. |

On a combined control with these forms, a bad assignment inside an arrow
function and an unresolved import type, `caldril-index index` matched all seven
native diagnostic codes and starting positions. The valid enum control
had no diagnostic.

The native CLI has a separate [declaration diagnostic step](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/compiler/program.go#L2314-L2334).
With ESNext modules, target ES2026 and strict checking,
`export const C = class { private x = 0; };` passed `tsc --noEmit`.
Adding `--declaration` produced TS4094 on `C`, even with `--noEmit`.
The [declaration transformer](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/transformers/declarations/tracker.go#L138-L146)
reports the private member. Caldril requests no TypeScript declaration
output, so the standing safety comparison excludes this separate check.

## Imports and profile allowances

Compiler `452235eb` compared with `88ff838f`. This focused run uses
210 fixtures in `import-controls.txt` and the original pinned captures.
All source files, including unused declarations, are checked before
profile queries ask for individual types. This matters when an index
signature depends on its own keys. A query at a later use could previously
determine the cached type before the declaration was checked.

### Checking before a profile change

**A refusal can be relaxed only after the raw checker reports every
TypeScript error it could mask.** Review the affected complete programs
as well as isolated examples under the fixed compilation settings.
Require the same file, code and both UTF-16 offsets. An unrelated error,
a host error or a second profile refusal cannot cover a missed error.
Keep a negative compile test for each confirmed case under §1, rule 4.

The new `allowance.py` runs both compilers afresh. It fails on a missed
checker error, an isolated target that no longer reproduces, an incomplete
check, a missing negative control or an unsafe path into lowering.
Its [replay of all isolated inputs](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/allowance-isolations.csv) confirmed
the sole native error on each of the 283 examples.

| Earlier result | Inputs | Exact raw matches at `452235eb` |
| --- | ---: | ---: |
| Only profile refusals | 40 | 40 |
| Profile and other diagnostics without a top-level TS code | 17 | 15 |
| Other diagnostics without a top-level TS code | 3 | 3 |
| At least one top-level TS code | 223 | 223 |
| Total | 283 | 281 |

The earlier total of 60 results with no top-level TS code includes the
first three rows. All **240 TS2307** targets
now match in the raw checker. Static imports and re-exports use the
same checker logic during analysis and compilation, including inside
ambient modules. The checker looks up supplied files, including package
declarations in the supplied `node_modules` paths. The linker still
requires an exact manifest reference. The public diagnostic preserves
the manifest advice without charging for a duplicate error.

**Two isolated checks were open at `452235eb`.** A circular default produced
TS2716 on `a.ts` instead of the native location in `b.ts`. An argument to
a generic call with a generator in `nestedCallContextualTypeCheckOrder.ts`
was missing TS2345. Neither entered lowering. Neither the 281 matches nor
the lack of emitted modules clears the remaining 236 original targets
that could not be isolated. No allowance was implemented.

### Library and declaration files

The profile's iterator declarations now describe their existing members
directly. The three invalid base clauses made `return` accept a wider
completion type because a completed `next` can yield `undefined`.
Removing those clauses retained the method signatures, generic defaults
and overloads. The pin found no change to user diagnostics across 271
focused native comparisons. Every safety run now checks the supplied
profile library with an empty project first. It produced **zero** errors
in that control and in the 207 complete projects.

The earlier TS2451 on `console` in
`isolatedModulesShadowGlobalTypeNotValue.ts` came from assigning module
scope to project declaration files after the native parser had collected
their references as scripts. The worker now calls the pin's own
[reference collector](https://github.com/microsoft/TypeScript/blob/502a981024b79219b447ed5f376a529df50118e3/tsc/internal/parser/references.go#L11-L68)
again after applying Caldril's file scope. This removes the false collision
in a nested module and restores the genuine collision in a direct
`declare global`. A local declaration remains local with or without an
explicit `export {}`. Ambient library declarations keep their original
scope.

For `declare global { var console: Console; }` the two checkers report
TS2451 at `console`, range `[21, 28)`. The public compiler issues **one**
out-of-profile diagnostic there and preserves TS2451 in a note. No
additional block or `var` diagnostic is emitted. A legal TypeScript
merge of `interface Array<T>` still gets the built-in refusal on
`Array` independently. No prohibited declaration is installed in the
runtime globals.

### Analysis under the original fixture settings

| Measured item | Earlier | Current |
| --- | ---: | ---: |
| Configurations with no differences out of 300 | 191 | 254 |
| Native-clean configurations with no differences out of 133 | 98 | 133 |
| Matching published type rows on those clean inputs out of 6,791 | 6,695 | 6,791 |
| Matching type queries on clean inputs out of 42,286 | 42,113 | 42,286 |
| Matching symbols on clean inputs out of 89,811 | 89,811 | 89,811 |
| Matching overload selections on clean inputs out of 568 | 568 | 568 |
| Matching instantiated signatures on clean inputs out of 568 | 531 | 568 |
| Missing native errors on 147 negative configurations | 53 | 41 |
| Extra Caldril errors on those negative configurations | 11 | 11 |
| Differences across all measured sites | 474 | 185 |

The site comparison cleared 289 differences, changed two type displays
that still differ and introduced no new differing sites. The
[remaining differences](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/import-replay-gaps.csv) include the negative,
mixed and configuration cases. The isolated test host now queries
directly visible enum values when upstream requests declaration
diagnostics before type queries. It cannot discover all visibility
through inferred exported types. Public analysis preserves JSX for
indexing. Compilation still has no JSX option and diagnoses TS17004.

### Safety under the fixed Caldril settings

The [stage table](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/import-stages.csv) covers 298 eligible configurations
and 207 distinct projects. Both runs used the same compiler options.
The nine projects whose native diagnostic lists changed all included
declaration files. Replaying the old declarations on the new host
reproduced the new project diagnostics in all nine. The new declarations
on the old host reproduced the old results. None changed verdict.

| Native rejects under Caldril settings | Earlier | Current |
| --- | ---: | ---: |
| Distinct projects | 147 | 147 |
| All native errors present in raw checker | 26 | 117 |
| Some missing, checker reported at least one error | 75 | 23 |
| Checker silent | 46 | 6 |
| Raw checker observation incomplete | 0 | 1 |
| Reached lowering without producing a module | 0 | 0 |
| **Native tsc rejects the program, and Caldril produced a module** | **0** | **0** |

Among 137 rejected inputs with identical reference diagnostics and a
complete raw observation on both builds, missing code-and-span matches
fell from 478 to 51. The new observation just before the profile counts
the TS errors in the project diagnostic bag. Of 147 rejected projects,
129 had both complete observations. On these, 34 native errors were
missing from the raw checker and all 34 were also missing before the
profile. Truncated or absent observations never count as matches.

The same 35 of 60 native-accepted inputs produced modules. The raw
checker reported extra errors on four native-accepted inputs in each
run. Nineteen inputs hit limits in each run. The sets differed by one
replacement. `checkOrderStableInstantiationErrors.ts` reached a type
limit and `privacyFunctionCannotNameParameterTypeDeclFile.ts` now
completed with a refusal. All 19 permanent negative regressions passed.
The build passed 666 focused C# tests, 65 comparison tests and three
native declaration tests. The opt-in C# worker was exercised separately
by the safety and allowance probes.

### Valid TypeScript work list at `452235eb`

At that checkpoint, 518 of 5,986 native-clean configurations had
differences at their last observation. The 472 affected fixtures had
4,848 type differences and 175 instantiated signature differences.
The inventory combined four builds, including 12,360 fixtures last
observed on `bf556dfb`. It was the starting list for the next replay.

## Replaying outstanding valid TypeScript

Compiler `3d1e5c87` compared with `452235eb` on the same pinned inputs.
We froze the 472 fixtures from the previous work list as
`clean-controls.txt` and kept every configuration. We also repeated
the separate 210 import controls. Together they cover 682 fixtures
and 890 configurations. These are selected inputs. None of the
full-corpus rates above are updated by this run.

### Checking the two isolated misses

The raw checker now covers **283 of 283** isolated native errors with
the same file, code and half-open UTF-16 span. All 283 programs stopped
before lowering. The [isolation table](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/allowance-isolations.csv)
retains the earlier checkpoint in the columns ending in
`_at_452235eb`. Two inputs still have additional Caldril checker diagnostics.
Nine project diagnostics use different spans from the raw checker, and
four public results show only a profile refusal. The raw checker, the
project diagnostic bag and the user-facing refusal are separate
observations.

* In `checkOrderCircularDefaults.ts`, both declarations participate in
  the same cycle. TypeScript reports TS2716 on the declaration that
  re-enters the pending check. Caldril now visits supplied dependencies
  first, following static references before dynamic ones. Reversing
  the root order moves the error as it does in the pin. Public results
  keep the caller's file order and source positions.
* In `nestedCallContextualTypeCheckOrder.ts`, the generator needs an
  implicit contextual receiver only if it uses `this`. The binder
  already records that fact, including uses in nested arrows. Using
  the flag restores TS2345 at the argument and fixes the dependent
  overload, symbol and type queries.

The 236 original targets without an isolated reproducer are still open.
No allowance follows from this result. Check the affected complete
programs before relaxing any profile rule.

### Valid inputs and the two diagnostic directions

The earlier inventory mixed builds. Of the 472 fixtures, only 194
still had a native-clean difference when we ran them all on
`452235eb`. The table compares this fresh baseline with `3d1e5c87`
on the same 522 native-clean configurations.

| Measurement | Earlier | Current |
| --- | ---: | ---: |
| Fixtures with a remaining clean difference | 194 | 147 |
| Configurations matching at every site | 322 | 370 |
| Errors reported only by Caldril | 1 | 0 |
| Matching published type rows out of 18,141 | 17,455 | 17,727 |
| Matching type queries out of 117,347 | 116,633 | 116,904 |
| Matching symbol and alias queries out of 248,844 | 248,844 | 248,844 |
| Matching selected overloads out of 1,536 | 1,536 | 1,536 |
| Matching instantiated signatures out of 1,536 | 1,471 | 1,504 |
| Differences at all measured sites | 780 | 475 |

The extra error was TS5115 on `syntheticDefaultImportTypeInference.ts`.
Treating a synthetic module wrapper as a generic object recursively
instantiated its exports. The checker now excludes that wrapper as
upstream does. Ordinary object literals still capture type parameters.

The display changes cover generic local classes, visible UMD names,
recursive property annotations, generic function arguments, conditional
signature lengths and inaccessible recursive instantiations. A
`typeof import("./lib").y` query also distinguishes the complete type
from a single token. The raw token follows TypeScript's location rules.
The index still links the token to its exported value and gives the
value's type. An internal error type on a token does not by itself
mean there is a TypeScript diagnostic.

The separate import controls kept all 133 native-clean configurations
exact. Across both selections, 335 previously different sites now
match, 15 changed but still differ and no new site began to differ.
The [grouped results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/clean-replay-gaps.csv) include all configurations.
Among the remaining 32 clean signature differences, 28 concern
instantiated text and four concern the displayed type arguments.

| Negative configurations under fixture options | Native errors missing from Caldril | Caldril errors absent from native | Caldril silent |
| --- | ---: | ---: | ---: |
| 12 in the 472-fixture selection | 38 | 0 | 7 |
| 147 in the import controls | 39 | 11 | 13 |

The first row includes 24 TS2823 diagnostics for import attributes
and assertions on re-exports, and 14 TS1295, TS1484 or TS2866
diagnostics in `isolatedModulesShadowGlobalTypeNotValue.ts`.
The import controls previously had 41 missing and 11 extra errors.
Counts use exact locations, so a location change can contribute in
both directions. The two mixed-language and 74 configuration cases
are counted separately in the machine-readable results.

### Compilation and global errors

The [stage table](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/compile-replay-stages.csv) covers 212 distinct
projects. It includes all 298 eligible configurations of the import
controls and all 12 negative configurations of the other selection.
The native reference ran under Caldril's fixed settings on the same
sources. The 19 permanent negative programs are separate controls.

The first observation on `3d1e5c87` excluded diagnostics without a
source file. That dropped TS2318 for a missing `AbstractModuleSource`
in seven import-source projects. Three appeared silent and four appeared
partial. The compiler already reported these errors. The observer in
`9a182b30` records globals at the native empty path and zero span.
The repeat used the same inputs, libraries and options. Every public
diagnostic, compilation outcome and file-specific raw error stayed
the same. All 283 isolated checks also passed on the corrected observer.

| Distinct projects under Caldril settings | Import controls | Other negative controls | Total |
| --- | ---: | ---: | ---: |
| Native accepts | 60 | 1 | 61 |
| Native rejects | 147 | 4 | 151 |
| Every native error covered by the raw checker | 126 | 2 | 128 |
| Raw checker reports errors but misses at least one | 17 | 1 | 18 |
| Raw checker silent | 3 | 1 | 4 |
| Raw checker observation incomplete | 1 | 0 | 1 |
| Native rejects and lowering ran without a module | 0 | 0 | 0 |
| **Native tsc rejects the program, and Caldril produced a module** | **0** | **0** | **0** |

The target for the last row is zero. All 19 permanent regressions
passed, and the empty project reported no library errors. The same
35 accepted projects produced modules. Four native-accepted projects
had extra raw checker errors. The same 19 projects hit resource limits,
including `checkOrderStableInstantiationErrors.ts` where the raw
observation did not complete.

At `9a182b30`, four complete inputs depended on a later refusal or another error.

| Fixture | Native error missing in raw checker | Public result |
| --- | --- | --- |
| `generatorYieldContextualType.ts` | TS2322 | Profile refusals only |
| `typeOnlyESMImportFromCJS.ts` | TS2318 | Profile refusals only |
| `importAttributes2.ts` | TS2318 | Profile and project diagnostics |
| `deepIndexedAccessChainConstraintCheckOrder.ts` | Two TS2339 errors | Function value incompatibility |

This is why matching every isolated example does not establish checker
parity or justify relaxing a profile rule. The [work list](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/remaining-clean.txt)
then had 147 fixtures covering 152 native-clean configurations with
differences. The [inventory](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-inventory.json) then contained
11,902 fixtures last measured on `bf556dfb`. That run passed
434 focused C# tests and 65 comparison tests. The opt-in worker ran
separately in the safety probes.

## Import and generator replay

### Analysis under fixture settings

The comparison used the same pinned native captures for `9a182b30`
and `9d35754d`. The two disjoint lists in the compiler contain 406
fixtures with 514 configurations. The 239 main fixtures exercise
imports, aliases, generators and indexed access. The other 167 come
from the earlier 682 and exercise similar constructs, including
asserted return types. This was a focused replay.

| Configurations | Main selection | Cross-checks |
| --- | ---: | ---: |
| Native-clean TypeScript | 113 | 166 |
| TypeScript with semantic errors | 130 | 45 |
| Configuration / mixed / recovery / unavailable | 14 / 13 / 21 / 12 | 0 / 0 / 0 / 0 |
| Clean configurations exact across every metric, before → after | 106 → 113 | 127 → 127 |
| Native-only errors on negative configurations | 178 → 24 | 11 → 8 |
| Caldril-only errors on negative configurations | 2 → 1 | 8 → 8 |
| Negative configurations with no Caldril error | 35 → 5 | 0 → 0 |
| Differences across all metrics and groups | 1,628 → 1,335 | 187 → 178 |

The main selection now agrees at all 1,475 clean type queries
(including all 1,252 published rows), 1,267 symbol queries, 79
overload selections and 79 instantiated signatures. The cross-checks
still have 132 type display and eight signature differences on 39
clean configurations. Across both lists, 396 of 514 configurations
matched exactly. Comparing individual sites cleared 177 diagnostic,
77 type, 42 symbol and six signature differences, with no introduced
differences. See the [remaining groups](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/attribute-replay-gaps.csv)
and `attributeReplay` in [the results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-results.json).

The checker now checks a generator's instantiated protocol against
its declared return type. It follows erased aliases through named
re-exports, stars and namespace wrappers and distinguishes value
lookup from a legal type query. The printer preserves visible names
from a single asserted return and retains import attributes when
the rendered path still resolves to that module. The comparison
host now uses the importing file's mode for named type specifiers.
Only a declaration-level type modifier or an import type can override
that mode. This accounts for eight TS2305 errors and related changes
to symbol targets.

The negative group still includes nine TS2339 sites across four check
orders for the [post-pin correction](accepted-differences.md#finite-indexed-access-after-the-pin).
Other gaps in the main selection include verbatim module restrictions,
ESM resolution-mode diagnostics and the distinction between TS2591
and TS2307. The 12 unavailable configurations and recovery groups
stay in their own denominators.

### Safety under Caldril settings

The full-project replay uses the original 212 projects plus 202
from the import and generator selection. Nineteen source hashes
overlap. The [stage comparison](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/attribute-stages.csv) counts each
of the **395** hashes once. The reference rechecked the same projects
under the compiler's fixed options and declaration library. Native
results, compilation outcomes and the set of 53 inputs that produced
modules were identical across revisions.

| Distinct projects | `9a182b30` | `e7c04157` |
| --- | ---: | ---: |
| Native rejects under Caldril settings | 285 | 285 |
| Raw checker covers every native error | 196 | 249 |
| Raw checker reports errors but misses at least one | 54 | 34 |
| Raw checker silent | 34 | 1 |
| Raw observation incomplete | 1 | 1 |
| Native accepts under Caldril settings | 110 | 110 |
| Native accepts, raw checker reports an error | 5 | 5 |
| Native rejects and lowering ran without a module | 0 | 0 |
| **Native tsc rejects the program, and Caldril produced a module** | **0** | **0** |

The last row has a target of zero. There were 20 resource-limited
compilations, including the incomplete raw observation for
`checkOrderStableInstantiationErrors.ts`. Where observed, raw
native-only diagnostics fell from 177 to 71 and Caldril-only diagnostics
from 218 to 217. No project gained a missing or extra site.
The count of missing sites includes errors from the pinned compiler
that later upstream revisions corrected.

Of the original four silent projects, the raw checker now matches
TS2322 in `generatorYieldContextualType.ts` and TS2318 in
`typeOnlyESMImportFromCJS.ts` and `importAttributes2.ts`. Caldril's
default library lacks `ImportAttributes` and `AbstractModuleSource`.
The checker now reports the required global when native does. A
caller-supplied declaration can satisfy it during analysis.
An invalid unused source-phase import stops at its clause error
before the global is requested. In the wider selection, runtime
imports of explicit declaration paths also receive TS2846. The
compiler and reference both read the existing permission to import
`.ts` files from `CompilerOptions.Profile`.

The remaining silent project is `deepIndexedAccessChainConstraintCheckOrder.ts`.
It produced no module. The later upstream correction explains the
difference without removing it from any count. All 19 permanent
negative controls passed. The checker matched each of the 283
isolated targets before the profile. Two reductions still have
additional errors, the same two as before. The empty project produced
zero library diagnostics.
The profile and the shipped declarations are unchanged.

### Scope of the updated work list

The [work list](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/remaining-clean.txt) fell from 147 to 142 fixtures
covering 145 native-clean configurations. The [inventory](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-inventory.json)
combines five builds. Only 406 fixtures were refreshed at `9d35754d`,
and 11,758 still use the full-corpus checkpoint. The later compile-only
change at `e7c04157` affects project alias resolution. It was verified
by repeating the safety checks separately. The focused build passed
617 C# tests and 65 comparison tests. The final project change passed
156 focused C# tests, including the new isolated regression. The
opt-in worker ran separately for the compilation probes.

## Full corpus replay

The fresh Caldril capture at `3382e4e5` covers **13,212 fixtures and 15,885 configuration
entries**. The comparison reuses the audited native capture at the
same pin, with the same source bytes, check order, libraries and option
matrices. No Caldril answers came from the old run. All selected fixtures
returned, including the large union and intersection stress case.
Eleven native fixture failures and 26 unavailable configurations remain
explicit status differences. A second source-only probe below handles
those that can run without the fixture options.

### Checker results under fixture options

| Group | Configurations | Exact at `bf556dfb` | Exact in full replay |
| --- | ---: | ---: | ---: |
| Native-clean TypeScript | 5,986 | 5,262 | 5,890 |
| TypeScript with semantic or global errors | 6,193 | 4,888 | 5,626 |
| Configuration diagnostics | 1,689 | 1,396 | 1,545 |
| Mixed input | 1,191 | 229 | 258 |
| Syntax recovery | 800 | 16 | 16 |
| Unavailable configurations | 26 | 0 | 0 |
| Total | 15,885 | 11,791 | 13,335 |

An exact configuration agrees on every measured diagnostic, type,
symbol, overload and instantiated signature. On native-clean TypeScript
the checker matched **203,980 of 204,215 published type rows** (99.88%).
It reached all of them. The larger direct query set matched 380,096
of 380,344 types, all 554,106 symbols, all 12,394 overload selections
and 12,376 of 12,394 instantiated signatures. The remaining 248 type
and 18 signature differences span 96 configurations in
95 fixtures at this checkpoint. A disagreement in printed text
can reflect a semantic difference. The comparison retains both values.

| Direction under fixture options | `bf556dfb` | Full replay |
| --- | ---: | ---: |
| Extra Caldril errors on native-clean TypeScript | 117 in 64 configurations | 0 |
| Missing native errors on negative TypeScript | 2,745 in 787 configurations | 1,756 in 375 |
| Negative configurations with no Caldril error | 404 | 164 |
| Extra Caldril errors on negative TypeScript | 660 in 214 configurations | 532 in 163 |

Of the 1,756 missing occurrences, 41 have the same code elsewhere in the
file and 351 have a different code at the same span. The other 1,364
are unpaired. These counts retain duplicates. The 164 silent
configurations concern fixture settings. Only the separate experiment
with Caldril settings can establish whether a module was produced for a
program rejected under those same settings.

| Site comparison across all groups | Cleared | Newly different | Changed, still different | Unchanged difference |
| --- | ---: | ---: | ---: | ---: |
| Semantic and global diagnostics | 1,582 | 43 | 0 | 9,331 |
| Types | 25,004 | 50 | 615 | 27,427 |
| Symbols | 693 | 0 | 0 | 10,971 |
| Selected overloads | 88 | 0 | 0 | 847 |
| Instantiated signatures | 1,112 | 0 | 23 | 1,259 |
| Syntax | 0 | 0 | 0 | 7,264 |
| Status | 0 | 0 | 0 | 72 |

There are **57,902** outstanding observations, down from 86,288.
The 93 new differences matter even when total errors fall.
The grouped work list for this checkpoint partitioned every observation,
including duplicates, unavailable rows and both diagnostic directions.
The current [grouped work list](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/families.csv) includes the focused
replay below. Its example lines refer to the updated inventory.
A family describes the observed difference. Each proposed shared fix
still needs controls and a site-by-site replay.

Relative to the first complete replay, the final full build cleared
68 type differences and 19 diagnostic differences. It introduced no
new discrepancy at any measured site. The 93 newly different sites
above compare with the older `bf556dfb` checkpoint.

The first replay used the checker and compiler at `12e2c0f0` and
matched 613,939 published types. Its binaries included an experiment in
public position-query formatting, which the index golden test caught
and we removed. Neither comparison worker calls that formatter.
The final run is a fresh capture of every fixture and every compile
probe on one build, including the fixes found during the first pass.

## Full safety sweep

**Native tsc rejects the program, and Caldril produced a module**

The target is zero. Caldril emitted modules for **0 of 7,936** rejected
upstream source sets, down from three in the first sweep. None of the
rejected sources recovered separately produced a module.
The separate Exercism sample has **eight** such modules. The [policy report](policy-review.md#eight-exercism-modules-rejected-by-the-pin)
explains all eight and retains them in the raw count.

The native worker used the fixed compiler options and actual profile
declarations exported by the same Caldril build. It started fresh programs,
ignoring fixture options. Every distinct project went through both
workers, including those accepted by native. The empty-project library
control was clean. With project sources present, 2 distinct library
diagnostics were kept separate from user errors.

| Selection | Configurations | Distinct source sets |
| --- | ---: | ---: |
| Available TypeScript-only projects | 14,555 | 11,930 |
| Native accepts under Caldril settings | 5,165 | 3,994 |
| Native rejects under Caldril settings | 9,390 | 7,936 |
| Rejected, reached lowering without a module | 0 | 0 |
| Rejected, produced a module | 0 | 0 |
| Accepted, produced a module | 1,220 | 982 |

The 14,555 configurations include all 6,193 semantic-negative cases,
5,984 clean cases with TypeScript input, 1,689 configuration cases
and 689 syntax recovery cases. The exclusions are 1,191 mixed cases,
111 recovery cases containing other file types, two empty source lists
from JavaScript fixtures and 26 failed configuration entries. Separate
fixture failures never entered that configuration count. A source set
is defined by file order, paths, text and entry point. The probe uses
the last non-declaration source as the entry point, with no entry for
a declaration-only library. Both workers see identical paths. For 17
distinct Windows-path projects they use virtual roots such as `/C/`.
No import strings or source text were rewritten. This is not a Windows
filesystem simulation.

### What the wider selection found

The first complete pass found **three emitted modules** and one further
program reaching lowering without a module. All three modules remain
in the recorded before result. No diagnostic code was filtered.

* `reachabilityChecksIgnored.ts` and
  `reachabilityChecksIgnored_promoted.ts` contained an unused
  `@ts-expect-error`. Under Caldril settings the unreachable line does not
  consume the directive. Analysis reported TS2578, while compilation
  had only collected bind and check errors. Compilation now shares the
  program’s unused-directive check. It preserves underlying errors even
  when a comment suppresses them for analysis. Both fixtures are negative
  §1 rule 4 compile tests. Each stops at the comment, before the profile
  or lowering. A minimal TS2578 example joins the permanent controls.
* `variableDeclarationDeclarationEmitUniqueSymbolPartialStatement.ts`
  compiled with a computed key. The declaration of `Symbol()` incorrectly
  gave native TypeScript a service token in an ordinary `const`. Native
  reported TS2464. The shared declaration now returns `symbol` when
  there is no inferred service type. Native accepts the original and
  two smaller examples, and they still compile. The controls also
  require rejection of forged tokens and assignments between different
  symbol identities. The new declaration uses `never` as the default.
  `Token<never>` and an open generic service can now receive TS2322
  where the profile already refused the service.
* `declarationEmitClassMemberWithComputedPropertyName.ts` had the same
  declaration mismatch. After correcting it, the full program still
  needs unsupported computed static-member reads. A `NotBuiltYet`
  diagnostic now stops it before lowering. Supported literal static
  reads and computed instance keys have positive controls.

All 20 permanent reduced programs failed compilation as expected,
with exact native and checker evidence. The [per-project CSV](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/safety-corpus.csv)
includes the checker result, public outcome, lowering entry, diagnostic
codes and one example configuration for each source hash.

### Follow-up on comment directives

Comparing the sets of emitted modules exposed one regression at
`3382e4e5`. Caldril reported TS2578 on the valid fixture
`conformance/directives/ts-expect-error-nocheck.ts`. It was the only
source set in the sweep containing both `@ts-nocheck` and
`@ts-expect-error`. At `65dba39e` the last leading `@ts-check` or
`@ts-nocheck` controls whether Caldril reports unused expectations.
The fixture compiles again. Actual type errors still stop Caldril
compilation, even under `@ts-nocheck`.

The [focused replay](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-results.json) records this fixture, the
three original module findings and eight directive controls under
`fullReplay.directiveFollowUp`. Both unused directives still stop
compilation before lowering. The full counts and per-project CSV
remain at `3382e4e5`.

### Where compilation stopped

Under fixed settings native identified 606 source sets with syntax
errors and 7,330 semantic or global rejections. Of the latter,
the raw checker covered every native occurrence on 6,890, missed
some on 318, and reported none on 80. On 42 the
raw observation was incomplete. Both pre-profile observations were
clean on 41 semantic rejections stopped solely by profile
refusals. These are masking risks for any future allowance.

The first pass reported 47 internal errors across accepted
and rejected projects. The follow-up reported **33**.
The compiler now checks unsupported stored generic signatures, writes
through assertions, non-task awaits in destructuring and primitive object
bindings before lowering. It also handles detached decorator signatures
without dereferencing a missing source file. Remaining internal failures
are compiler bugs. Of 589 distinct limits, 527 hit the
diagnostic cap and 62 hit other resource limits. A limit or
an internal error gives no evidence of checker agreement even when
no module was emitted.

### Recovered sources and the pin decision

The pinned test runner recovered virtual files for the 33 fixtures
with failed configuration or fixture captures. Four had JavaScript or
JSON inputs. The remaining 29 TypeScript source sets are reported
separately. Native rejected 11. All 11 now have complete raw checker
coverage and none entered lowering. The two previously incomplete
cases were `parameterInitializerBeforeDestructuringEmit.ts` (TS1346
and TS1347 for a strict directive and non-simple parameters) and
`keyofDoesntContainSymbols.ts` (symbol keys). Two native-accepted
stress programs hit Caldril limits, `binderBinaryExpressionStress.ts` and
`declarationEmitOversizedCachedType.ts`. The source-only replay cannot
recover the original option matrix or replace missing analysis rows.

**Pin decision retained.** For
`deepIndexedAccessChainConstraintCheckOrder.ts`, Caldril keeps the
[post-pin finite-chain correction](accepted-differences.md#finite-indexed-access-after-the-pin).
All four fixture configurations remain counted as silent against the
pin. The second native run also rejects this input. Caldril refuses an
incompatible function representation before lowering. No module is
produced. This case remains visible even if other diagnostics converge.

## What counts as the same information

For checker triage, **count the same information as a match**. An exact
text comparison remains available to reproduce upstream baselines. The
[display pairs](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/display-equivalence.csv) show every additional match,
including both strings, the site, the build and how many times the site
occurs in published baselines.

| Measurement | Expected | Exact | Same information, different text | Combined | Still different | Missing |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Full replay, published rows | 638,280 | 614,001 | 21 | 614,022 | 11,901 | 12,357 |
| Full replay, published rows on clean TypeScript | 204,215 | 203,980 | 13 | 203,993 | 222 | 0 |
| Focused replay, published rows on clean TypeScript | 27,198 | 26,998 | 9 | 27,007 | 191 | 0 |
| Focused replay, all type queries on clean TypeScript | 34,592 | 34,389 | 9 | 34,398 | 194 | 0 |
| Focused replay, instantiated signatures on clean TypeScript | 2,097 | 2,083 | 0 | 2,083 | 14 | 0 |

These populations overlap. The full replay uses saved observations at
`3382e4e5`. The focused replay uses `b740d670`. The full published result
rounds to 96.20% either way. The 479 extra published rows stay outside the
numerator. None of these adjustments affects diagnostics or safety.

The pinned TypeScript parser compares two complete displays at the same
source location. It ignores redundant type parentheses, some spacing,
equivalent string and property quotes and optional member separators.
A second pass allows reordering union members while preserving duplicates.
For example, `Foo | Box` and `Box | Foo` carry the same alternatives.
The nine focused clean matches consist of three quote changes and six
union reorderings. No corresponding symbol or overload may differ.
Instantiated type arguments must still match in order.

**More detail needs evidence.** For example, in
`declarationEmitUnserializableTypes.ts`, Caldril expands a recursive result
where the pin prints `any`. Extra structure could be useful to the indexer.
It could also come from expanding the wrong generic instantiation.
A changed alias needs the same declaration target and type arguments in
scope. A longer recursive expansion needs matching member types and cycle
boundaries. Until checked, both stay open. Missing observations, truncated
displays, changed modifiers and lost union alternatives get no credit.
This comparison checks displayed information. It cannot establish general
type equivalence or assignability.

## Focused checker replay

The [selection](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-replay.txt) contains 1,906 fixtures and 2,640
configurations. It targets parameter scopes and renamings, `super`,
destructuring, spreads, Node and JSON modules, JavaScript checking, type
display and the three proposed allowances. It includes controls. One
native configuration was unavailable. Both builds used the same captures.

| On this selection | `3382e4e5` | `b740d670` |
| --- | ---: | ---: |
| Exact configurations across all groups | 1,639 | 1,887 |
| Raw differences | 28,505 | 24,110 |
| Missing native errors on 819 negative TypeScript configurations | 739 | 230 |
| Negative configurations with no Caldril error | 75 | 22 |
| Extra Caldril errors on negative TypeScript | 375 | 90 |
| Extra Caldril errors on 776 clean TypeScript configurations | 0 | 0 |
| Different type displays on clean TypeScript | 244 | 203 |
| Different instantiated signatures on clean TypeScript | 18 | 14 |

On clean TypeScript all 33,851 symbol queries and 2,097 overload choices
matched. No clean site became different or changed to another mismatch.
Across all groups **4,423 differences cleared**, 28 appeared and 66
changed while remaining different. Cleared sites include 2,101 diagnostic
occurrences, 1,363 types, 754 symbols, 13 overload choices, 33 signatures
and 159 syntax diagnostics.

All 28 new discrepancies are in JavaScript files. Ten missing-name
diagnostics changed from extra TS2591 to extra TS2580 with `types: ["*"]`.
The comparison counts a change of diagnostic code as a removal and an
addition. Eighteen sites now expose an error type where native reports
`any`. The test host follows the pin's per-file JS checking rules and
retains its raw plain-JS diagnostics. Of the 66 changed type differences,
64 are in JavaScript. Two in `declarationEmitComputedPropertyNameEnum2.ts`
still show a numeric index signature instead of the enum key.

### What still deserves work

The [inventory](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-inventory.json) and [families](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/families.csv)
use the latest measurement of each fixture. They retain 844 fixtures at `5fef05cc`,
1,646 at `b740d670` and 10,722 at `3382e4e5`. They contain 52,416 raw
observations across all groups. This is a work list across versions.
The [78 clean fixtures](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/remaining-clean.txt) account for 207 type
differences and 14 signatures. Four type differences are from the earlier
stress fixture `crossProductUnionIntersectionRepeatedPropDeclarationsNoOOM1.ts`.
After removing the nine verified display differences, [74 clean fixtures](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/remaining-clean-unresolved.txt)
still need investigation. Two signature differences involve type arguments.

The remaining valid TypeScript cases lean toward declaration printing,
mapped and conditional types, recursive instantiations and module
qualification. Their frequency in compiler tests says little about use
in everyday code. Give priority to unsafe modules, internal errors,
errors hidden by profile rules and wrong answers at ordinary use sites.
Defer cosmetic differences and retain the raw observations as controls.

### Safety under Caldril's settings

**Native tsc rejects the program, and Caldril produced a module — 0 of 981
distinct upstream rejections, target 0.** The focused check used 2,026
TypeScript-only configurations representing 1,433 source sets. Native
accepted 452. Of the 981 it rejected, Caldril rejected 251, refused 673
and stopped at a limit on 57. None entered lowering. Limits provide no
evidence of agreement. On the accepted side seven programs still hit
internal errors, all present at the earlier checkpoint. The raw checker
also reported errors on four native-accepted programs under these fixed
settings. Those are separate from the fixture-option results above.

Of 888 semantic rejections, the raw checker covered 826 completely,
50 partially and missed every error on eight. Four were unmeasured.
Seven silent programs stopped on profile rules alone. The eighth had
mixed profile refusals. Loosening rules without checker coverage would
remove a protection these programs currently rely on.

Two ordinary programs exposed gaps that the whole-project result missed.
Both compiled at `3382e4e5`. They now fail in the checker at the same
half-open UTF-16 spans as native.

| Program | Error | Span |
| --- | --- | --- |
| `const base = { x: 1, y: 2 }; const lit = { x: 3, ...base };` | TS2783, the spread overwrites the explicit property | [43, 47) |
| `const { x } = { x: 1, y: 2 };` | TS2353, excess property in the fresh literal | [22, 23) |

Both are permanent negative compile tests under profile §1 rule 4. All
22 reduced programs stopped before lowering with the expected checker
diagnostic. The checker also handles invalid spread operands, target-specific
parameter scope, unused signature renamings, nested uses of `super`,
Node resolution modes and supplied JSON declarations. The existing §10
restriction on `super` outside classes stays in force for compilation.

The separate [policy review](policy-review.md#calibration-and-the-safety-precondition)
still blocks all three proposed relaxations. The Exercism inputs yielded
the same seven [documented §6 cases](policy-review.md#eight-exercism-modules-rejected-by-the-pin).
The raw local safety check still fails. No profile rule was relaxed.

### Repeating these measurements

Use `checker-replay.txt` as `--only` with the harness README commands
for both builds. Run `diagnostic_risk.py` on each report and
`convergence.py` on the pair. Use `safety.py --corpus` with the
focused report to select all its TypeScript-only inputs. The display
check in `093137c1` uses `presentation.py` on existing reports, including
the earlier full report. It verifies the native input fingerprint and
the exact discrepancy list before reconciling published row counts.
See `focusedCheckerReplay` in [the results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-results.json) for
the counts, binary identities and settings.

The build produced no errors or warnings. The focused C# run had 591
passes and one opt-in stream driver skipped. The safety probe exercised
that driver separately. All 106 Python harness tests and 21 pinned parser
pair controls passed.

## Per-error safety follow-up

The [844 selected fixtures](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-safety-replay.txt) include regex,
triple-slash references, resource declarations, destructuring, recursive
types and all three allowance controls. Both builds used the same 1,273
configurations. No site regressed or changed to a different mismatch.
The 1,091 cleared differences comprised 1,090 diagnostic occurrences
and one type. There were no additional verified display matches here.

| Fixture settings | `b740d670` | `5fef05cc` |
| --- | ---: | ---: |
| Exact configurations | 999 | 1,085 |
| Raw differences | 9,822 | 8,731 |
| Native errors missing on 437 negative configurations | 862 | 117 |
| Extra Caldril errors there | 102 | 89 |
| Negative configurations with no checker error | 65 | 11 |
| Extra Caldril errors on 530 clean configurations | 0 | 0 |

All 380,204 clean symbol queries and 1,104 selected overloads matched.
There were 45 type differences and eight signature differences on those
clean configurations. This focused run leaves the last full headline
unchanged.

Under Caldril settings the same selection gave 1,237 TypeScript-only
configurations and 811 distinct source sets. **Native tsc rejects the
program, and Caldril produced a module — 0 of 644, target 0.** None reached
lowering. Caldril rejected 82, refused 364 and hit limits on 198. Among
590 semantic rejections the raw checker covered 534 fully, 48 partly,
seven silently missed all errors and one was unmeasured. Of 167 accepted
inputs, three saw extra checker errors. There were no internal failures
in the selection. Seven previously failing representation cases now
stop as unsupported implementations before lowering. Supported generator
resource initializers again allow suspension as the earlier tests require.

These measurements precede the later grammar and interface fixes. The
[checkpoint](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md) separates the evidence by build and scope.
See `checkerSafetyFollowUp` in [the results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-results.json).

## Second per-error reduction

The reduction ran on `ace2823a` and the replay on `4a2556ba`.
The second pass used the same TypeScript pin, fixed compiler settings,
library bytes and original 1,339 targets as the first pass. It replayed
all 511 existing witnesses and isolated another 381 in 4,648 total
attempts. Each successful reduction retained one native diagnostic at
the original path and half-open UTF-16 range, with clean syntax, project
and library diagnostics. The compiler received only the source and entry
point. The separate exponentiation controls below exercise syntax errors.

| Original checker observation | Sites | First pass isolated | Second pass isolated | Measured | Modules before fixes | Modules after fixes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Some native errors reported | 696 | 286 | 306 | 300 | 4 | 2 |
| All native errors missed | 524 | 148 | 499 | 499 | 0 | 0 |
| No raw checker observation | 119 | 77 | 87 | 17 | 0 | 0 |
| Total | 1,339 | 511 | 892 | 816 | 4 | 2 |

**Native tsc rejects the program, and Caldril produced a module.** The raw
count fell from four to two across the 892 isolated programs. The target
is zero. No other isolated program entered lowering on either build.
The fixed compiler replayed every witness. Of the 447 sites still lacking
one, 390 come from partially covered inputs, 25 from silent inputs and
32 from inputs with no raw checker observation. A further 76 witnesses
hit Caldril resource limits. These counts describe the per-error selection.

Across the same 892 witnesses, three more target spans matched in raw
checking and three more matched in public compilation. No previous exact
target match was lost. One additional await-operand case now has the
right raw span and a different public span. It stops before lowering.

| Emitted on `ace2823a` | Native diagnostic | Result on replay |
| --- | --- | --- |
| `controlFlowArrayErrors.ts` | TS2345 on the string passed to an array alias's `push` | Refused at the argument. The checker retains the alias's inferred type at initialization. Later writes to the original still determine its single §4 allocation. |
| `contextuallyTypeAsyncFunctionReturnType.ts` | TS2322 on `return` | Refused at the keyword. An awaited generic constructor now infers its own type argument using the pinned await context. The executor callback did not establish its result type. |
| `firstMatchRegExpMatchArray.ts` | TS2322 on a non-global match’s element zero | Module. §6 gives the whole match a string type. |
| `globalThisBlockscopedProperties.ts` | TS2339 on `globalThis.Infinity` | Module. §6 resolves the statically selected global binding. |

The array regression also covers chained aliases, indexed and spread
writes, and element-constrained search methods. The focused runtime
control checks the alias and original still refer to the same mixed
array after a legal write. Separately, all 84 saved exponentiation syntax
reductions now report TS17006 or TS17007 at the pinned span. Four small
assertion variants previously produced modules. Parenthesized operands
and unary right operands still compile. The standing §1 rule 4 checks
now cover 89 programs. Before the fixes, 15 of the 16 additions emitted
modules and one hit an internal lowering error. All 89 now report the
expected code and span before lowering. The focused run passed 322 C#
tests and 47 Python harness tests.

[Per-site results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-second.csv) ·
[Source programs, worker observations and manifests](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-second.zip) ·
[Standing regressions](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-safety-regressions.csv) ·
[Continuation instructions](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md)

## Reducing errors inside the same declaration

On `4a2556ba` the second pass reproduced all 892 witness hashes and
the same 447 unresolved sites in 4,648 attempts. The follow-up ran
on that compiler and on `f349b7c9`. Each run made 1,913 attempts,
including the 892 replays. The two runs used the same 1,339 targets,
source hashes, pin, library bytes and fixed settings. Every witness had
exactly one native error at the original path, code and half-open UTF-16
range, with clean syntax, project and library diagnostics.

| Original raw checker | Targets | Previous witnesses | New cuts | New context probes | Measured | Limited | No witness | Modules |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Some errors reported | 696 | 306 | 22 | 44 | 366 | 6 | 324 | 2 |
| Silent | 524 | 499 | 0 | 0 | 499 | 0 | 25 | 0 |
| No observation | 119 | 87 | 5 | 0 | 22 | 70 | 27 | 0 |
| Total | 1,339 | 892 | 27 | 44 | 887 | 76 | 376 | 2 |

The 27 cuts blanked siblings such as other statements in a function or
other names in a binding pattern. The 44 probes replaced surrounding
syntax while preserving the target text, line breaks and offsets.
For example, keeping a module specifier in a static import can isolate
TS2591 from TS1202 on an import assignment. Such a probe tests the error
in a changed context. All 71 new inputs passed the source-coordinate
audit and all 71 now have the exact raw checker error. Public compilation
shows it as a top-level diagnostic on 64. Five TS2322 and two TS2411
targets have a different public diagnostic.

**Native tsc rejects the program, and Caldril produced a module.** The
raw witness count is **2 before and 2 after**, with a target of zero.
These remain the §6 cases on match element zero and
`globalThis.Infinity` in the previous table. No other witness reached
lowering, and none hit an internal error. The gate exited nonzero.
The 76 limits and 376 sites without a single-error witness prevent a
complete per-error claim. The largest remaining partial group is TS2322
with 49 targets, 46 in TSX. A fixed-settings JSX error can prevent
isolating a second error in the same expression. The 26 remaining TS2318
errors have no unique source token. The original selection also records
51 configurations without a measurement.

### Smaller programs that exposed unsafe modules

Seven new cuts initially had no raw error and stopped only on profile
rules. They involved assertion calls, indexed access and defaulted tuple
bindings. Following those checks into the pin and testing smaller
standalone programs exposed **13 unsafe modules**. These additional
programs have their own denominator. They do not inflate the number of
upstream sites.

| New §1 rule 4 controls | Programs | Modules on `4a2556ba` | Modules on `f349b7c9` |
| --- | ---: | ---: | ---: |
| TS2775 inferred names in assertion targets | 5 | 5 | 0 |
| TS2776 assertion targets other than dotted names | 3 | 3 | 0 |
| TS2542 readonly mapped writes | 6 | 5 | 0 |
| TS2536 invalid keys on generic values | 3 | 0 | 0 |
| TS4105 private or protected keys on type parameters | 2 | 0 | 0 |
| TS7031 missing tuple elements in a parameter default | 2 | 0 | 0 |
| Total | 21 | 13 | 0 |

On the old compiler, six of the other eight controls hit profile
refusals and two reported TS2536 instead of TS4105. All **110 standing
controls** now stop before lowering. Each of the 106 semantic controls
must match the pin at raw checking, immediately before the profile and
in public compilation. Four also receive an independent profile refusal.
The worker calls that combination `refused`. A profile refusal without
the TypeScript error fails the check. Four syntax controls stop earlier.

The fixes port the pin's checks in `checkCallExpression`,
`checkIndexedAccessIndexType` and `padTupleType`. A separate valid
control exposed an internal lowering error when a rest binding consumed
an empty tuple tail. The copy now creates an empty array and traps if
an element unexpectedly occupies a `never` slot. A runtime test checks
both empty and nonempty tails. The profile and settings did not change.

One valid assertion control stores a call's `void` result in a variable.
With the project's standard libraries it compiles. A separate test using
`CompileProject` without linked libraries hit an internal error allocating
that variable. That library-free path remains open outside this fixed
settings comparison.

### Remaining checker gaps

On the same 887 measured programs, raw matches rose from 819 to 831
and public matches from 798 to 810. No prior exact match was lost.
Six additional raw matches came from programs that subsequently hit
limits. The worker summaries include these partial observations in
`targetChecked` (823 to 841). They stay out of the 887.

Of 56 measured targets still missed in raw checking, 37 have other
checker errors. Of the 19 silent inputs, 15 have only profile refusals,
two also have other Caldril errors, and two emit the §6 modules. The 15
include five TS2322 and five TS2731 cases. Check these before relaxing
any rule that masks them. The focused run passed 728 C# tests and 53
Python tests. The standalone safety probe exercised the stream driver
skipped by xUnit. This run leaves the full-corpus percentages unchanged
as historical measurements.

[Per-site outcomes](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-context.csv) ·
[Programs, manifests and worker results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-context.zip) ·
[Standing controls](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-safety-regressions.csv) ·
[How to continue](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md)

## Following errors hidden by profile refusals

At `d5cf857c` the second per-error pass covered the same 1,339 selected
sites as `f349b7c9`. Each build made 1,847 attempts. The pin, library,
options, original source hashes and entry points were fixed. A witness
requires exactly the target error at the original path and half-open
UTF-16 range, with no syntax, program or library error. This is a focused
replay of historical misses. It does not update the full-corpus scores.

**Native tsc rejects the program, and Caldril produced a module.** The gate
still reports **2 of 897 measured witnesses**, target zero. Both were
present on the previous build. No other measured witness entered lowering.
The [two §6 cases](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md#first-pass-checkpoint-at-ace2823a) depend
on a successful match having a string at index zero and the resolution of
`globalThis.Infinity`. Removing either result would change the profile.
They remain failures in the raw count.

| Original raw checker | Targets | Replayed inputs | New contexts | Measured | Limited | No witness | Modules |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Some errors reported | 696 | 372 | 10 | 376 | 6 | 314 | 2 |
| Silent | 524 | 499 | 0 | 499 | 0 | 25 | 0 |
| No observation | 119 | 92 | 0 | 22 | 70 | 27 | 0 |
| Total | 1,339 | 963 | 10 | 897 | 76 | 366 | 2 |

All 963 previous program hashes matched. The ten new witnesses preserve
the target text, file lengths, BOMs, line breaks and offsets. All ten
change surrounding syntax. Four give a destructured parameter a type
(TS2842), three remove unrelated initialization errors on private fields
(TS4105) and three isolate assignment errors (TS2322). The latter cover
a shorthand default, an iterator result and an async generator return.
Nine of the ten now match in raw checking and eight match in the public
diagnostics. The generic iterator result still has only a profile refusal.

Across the 897 measured inputs, raw matches rose from **839 to 853**
and public matches from **817 to 830**. No earlier exact match was lost
in raw checking, before the profile or in the public result. Ten further
raw matches come from runs that later hit limits and stay outside these
totals. The archived summaries count those partial observations too.
The 76 limits, 366 sites without a witness and 51 original configurations
without measurements prevent an exhaustive safety claim.

### What the smaller programs exposed

Of the previous 15 witnesses with no raw error and only a profile refusal,
ten now have their exact raw error. Five are TS2731 on implicit symbol
interpolation, four are TS2322 on async results, and one is TS2318 for
the missing global `ImportCallOptions`. The last has no source file
in native. Public compilation associates it with the input and therefore
misses the exact location comparison. Five earlier witnesses and one
new witness still stop only on profile rules. Check all six before
considering any related allowance.

We tried 99 smaller programs, including valid counterparts, and separately
checked the original source of a runtime test. The 99 include 78 native
rejections. Of these, **27 emitted before and 5 still emit**. One reads
`globalThis.Infinity`. Two access `.groups` on non-global constructor
matches and two iterate matches with the written flag `"g"`. Each pair
uses a literal pattern and a parameter. [Profile §6](../phase-3/03-profile.html)
specifies different result types for those flags. The pin sees the
general library signature. These five stay visible in the supplementary
results and overlap the same policy differences as the upstream gate.
The 21 native-clean controls kept their module decisions. Four explicit
symbol conversions previously hit internal errors and now receive a
not-built refusal before lowering.

The runtime test supplied one more unsafe module. In
`const page: Row = await Promise.resolve({ tag: "row", ... })` the pin
widens the tag to `string` and reports TS2322 at `page`. The former test
source is a permanent negative control. The valid runtime test now uses
`Promise.resolve<Row>(...)` and checks the original output and reference
identity. A conditional that returns a fresh object or `undefined` still
constructs the declared readonly result directly.

| New §1 rule 4 controls | Programs | Previously emitted | Internal errors | Only refused | Now emit |
| --- | ---: | ---: | ---: | ---: | ---: |
| TS2322 on async results | 28 | 19 | 0 | 9 | 0 |
| TS2741 on missing required properties | 5 | 4 | 0 | 1 | 0 |
| TS2731 on implicit symbol interpolation | 11 | 0 | 7 | 4 | 0 |
| Total | 44 | 23 | 7 | 14 | 0 |

The 44 controls consist of 43 of the 99 probes plus the runtime example.
Do not add overlapping populations. All **154 standing controls** now
stop before lowering with the expected TypeScript diagnostic. The 150
semantic controls require the exact error in raw checking, before profile
validation and in public compilation. Four syntax controls stop earlier.
Seventeen controls also receive an independent profile refusal.

The checker now uses the pin's `T | PromiseLike<T>` context for await
operands and nonliteral async returns. It checks awaited yield and
completion types when validating async generator annotations. The
compiler retains the checker’s keyword or name span and missing-property
diagnostic. Tagged templates pass their values directly. Untagged
interpolation checks for implicit conversion of a symbol.

### Why the regex and JSX sites remain open

All 23 original regex tokens reproduce their target error **and** at
least one companion in the pin. For example, `/{2,1}?/` has no atom
to quantify and its bounds are reversed. A property such as
`/\p{Invalid}/` lacks Unicode mode and names an unknown property.
Caldril's checker reports the target at the exact span on all 23 smaller
programs. Replacing the token with a valid bound or property of equal
width isolates the intended error in 20 cases. Three property tokens
are shorter than `\p{L}`. All 43 probes stop before lowering. The
changed tokens and the original multi-error tokens are both excluded
from the single-error total.

The 20 full sources behind these regex and assignment targets also ran
under the fixed settings. Six stopped on refusals and 14 hit limits.
The two full regex inputs reached limits after raw checking. Their
74 and 197 raw diagnostic tuples match the pin including multiplicity.

All 46 remaining partial TS2322 sites are in TSX files that also have
TS17004 under the fixed settings. Of those sites, 43 are in projects
that hit limits and three in projects that stopped on refusals. The
probe keeps JSX disabled. The
other outstanding TS2322 site is in `relationComplexityError.ts` and
had no original checker measurement.

The focused runs passed 827 C# tests and 58 Python tests. The stream
driver skipped by xUnit ran separately for the comparisons.

[Per-site outcomes](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-masked.csv) ·
[Programs, manifests and worker results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-masked.zip) ·
[Standing controls](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-safety-regressions.csv) ·
[How to continue](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md)

## Generic inference and augmentation imports

**Native tsc rejects the program, and Caldril produced a module.** The
per-error gate still reports **2 of 928 measured programs** against a
target of zero. No other isolated input reached lowering. A separate
search around six profile refusals found **48** modules on `d5cf857c`
and **12** on `f71653ac`. All **36** corrected programs now stop with
the native error before the profile. The three populations below overlap.
Do not add their counts.

| Input set | Native rejections measured | Modules before | Modules after | Target |
| --- | ---: | ---: | ---: | ---: |
| Isolated errors at upstream sites | 928 | 2 | 2 | 0 |
| Six replays and 240 related probes | 152 | 48 | 12 | 0 |
| Standing negative compile controls | 192 | 36 | 0 | 0 |

The comparisons use the same pin, library, Caldril settings and programs
on both builds. This focused run leaves the full-corpus scores unchanged.

### What let invalid programs compile

The larger iterator and enum callback examples both stopped at profile
rules. Smaller programs exposed two ways in which a storage decision
could hide a TypeScript error.

* **27 generic await cases.** In `async function f<T>(x: Promise<T>):
  Promise<T> { return await x; }`, the pin checks `Awaited<T>` against
  an unconstrained `T`. Storing the result as `T` had hidden TS2322.
  Twenty-five programs missed TS2322 and two missed TS2345.
* **Nine array cases.** For `pair<T>(a: T, b: T): T[]`, assigning
  `pair(1, "s")` to `(number | string)[]` used to fix `T` from the
  destination. Native inference rejects the second argument. Five
  programs missed TS2345 and four missed TS2322. An explicit
  `pair<number | string>(1, "s")` remains valid.

Compilation retains its fixed storage types. If it uses a storage
decision for an open awaited type, a writable array result or a fresh
promise result, it also runs TypeScript inference on the same bound
project with separate caches. This costs an additional check for those
projects. An inferred type can cross a file boundary, so checking only
the call site would miss errors in consumers. Both sets of errors
block lowering, without filtering by code. The second check supplies
diagnostics only. Analysis and indexing use ordinary TypeScript inference.

The [standing controls](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-safety-regressions.csv) add those 36
programs and two examples previously blocked by profile rules. All 192
pass the §1 rule 4 check. Each semantic control requires the expected
code and span in the raw checker, before the profile and in public
compilation. All stop before lowering. The unconstrained generic
`read<T>` from `MainAwaitsAGenericInterfaceAtItsInstantiatedType` is
now a negative control. The runtime test constrains `T` to the two
types it exercises, `number | string`.

### What the pin resolves in an augmentation

The pin's `parser/references.go` collects the name of a module
augmentation. It skips static imports and re-exports inside the block.
These can reuse a resolution collected in the same file. Supplying a
matching package file alone did not justify resolving the import.
The checker now observes that distinction. Controls cover `export {}`,
a top-level import and a type query. Four self-import probes still
miss secondary TS2303 errors. TS2666 and TS2667 already stop them.

Of the six previous witnesses that stopped solely at the profile, three
now give the exact native error in all three stages. They are
`discriminateWithOptionalProperty2.ts` and
`inferFromGenericFunctionReturnTypes3.ts` (TS2322), and
`globalArrayAugmentationWithAmbientModuleReexportMerge1.ts` (TS2307).
A fourth witness, `arrayFrom.ts`, gains the exact raw TS2322. Compilation
reports it on a wider span and still counts as a location difference.

### Why the gate remains above zero

The two [unchanged upstream examples](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md#every-isolated-input-that-reached-lowering)
rely on a string at match index zero and static selection of
`globalThis.Infinity`. The other three profile-only witnesses involve
`globalThis.console`, match groups and iteration over global matches.
The smaller examples reached the same [§6 rules](../phase-3/03-profile.html)
without the surrounding refusals.

* Eight use static dot or bracket selection of `NaN`, `Infinity`,
  `console.log` or `console.error`. The pin does not expose these
  global bindings as properties with the selected declarations.
* Four read `.groups` on a non-global match or iterate whole matches
  as strings with `g`. Each has a literal and a constructor version.
  Caldril distinguishes the flags. The general signature seen by the pin
  does not carry that information.

These cases remain in the counts. No profile rule or compile option
changed. All 94 native-accepted probes kept the same module decision.
Of these, 67 emitted and 27 were already blocked. The latter include
extra errors on explicit `Awaited<T>` annotations. Neither build had
an internal error in the 246 probes.

### Coverage of this reduction

Each build made 1,822 trials across the same 1,339 distinct targets.
All 973 earlier program hashes survived. Each new witness reproduces
only the requested native diagnostic at the same path and half-open
UTF-16 range, with no syntax, program or library error. Checks preserve
the target text, BOMs, line breaks and file lengths.

| Original checker | Sites | Previous inputs | New cuts | New contexts | Measured | Limited | No witness |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Partial | 696 | 382 | 4 | 27 | 407 | 6 | 283 |
| Silent | 524 | 499 | 0 | 0 | 499 | 0 | 25 |
| No observation | 119 | 92 | 0 | 0 | 22 | 70 | 27 |
| Total | 1,339 | 973 | 4 | 27 | 928 | 76 | 335 |

Four TS2430 cuts blank one inherited base and its comma. The other
27 change surrounding syntax to isolate recursion (ten TS7023 and
four TS7022), reads before assignment (seven TS2454 and three TS2565)
and early `super` use (three TS17011). All 31 match in raw checking.
Seventeen match publicly. The ten TS7023 cases get Caldril's own cycle
message and four TS7022 cases use a different range.

On the same 928 measured programs, exact raw matches rose from 884
to **888**, matches before the profile from 862 to **865**, and public
matches from 847 to **850**. No exact match was lost at any stage.
Ten more raw matches appear in runs that later hit limits. The machine
summary includes these partial observations. Of the 40 measured raw
misses, 34 stop with another TypeScript diagnostic, one has a mixed
refusal, three have only a profile refusal and two emit.

The 76 limits, 335 sites without a witness and 51 original unmeasured
configurations preclude an exhaustive result. The [23 regex tokens and
46 TSX sites](#why-the-regex-and-jsx-sites-remain-open) are still in
the unresolved population. The focused tests passed 969 C# cases and
61 Python cases. The opt-in stream driver skipped by xUnit ran separately
for the comparison.

[Per-site outcomes](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-inference.csv) ·
[Related probes and sources](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/inference-probes.csv) ·
[Programs, manifests and worker responses](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/per-error-inference.zip) ·
[How to continue](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/continue.md)

## Reproduce and inspect

Use the full comparison and policy review sections of the compiler
harness README for this replay. `policy_measure.py` and
`policy_gate.py` record evidence before returning a failure on the
outstanding local safety cases and incomplete controls. The older
selections below reproduce the history.

Apply the compiler and grammar series as described in
[the design](design.md#reproducing-the-branch-from-the-system-checkout).
From the compiler checkout, follow
`src/csharp/tools/TypeScriptGrammarCheck/reference-go/tscheck/README.md`.
The Go overlay uses the pinned upstream test runner without editing the
checkout. Run the standing comparison with `--safety-native`,
`--safety-dll` and `--std`. An analysis-only comparison reports module
safety as unmeasured. Use `valid-replay.txt` for the 306-fixture
comparison. Combine it with `scope-controls.txt` for the 389-fixture
run. See “Follow an error through compilation” in the harness README
for the same-settings probe and four-attempt reducer. Use `clean-controls.txt` and `import-controls.txt` for the
682-fixture comparison. Run `safety.py --recheck --out` with a fresh
output directory for each follow-up observer. The file
`safety-replay.txt` selects the 25 source fixtures behind the original
30 outcomes. The wider check uses
`safety.py --silent-only --recheck` against the complete checkpoint’s
diagnostic report, with a fresh output directory.

[Machine-readable results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/checker-results.json) include the reference
fingerprint, grouped counters, failure categories and safety settings.
The complete native capture fingerprint is
`524685664d3f7c6d482a8ff63e96139df61d6cfd8fe916113a99d9afd6edae1a`.
The comparison records per-site deltas and per-program outcomes.
Requests to the Caldril checker contain no upstream answers.

The main comparison isolates checker behavior from project discovery.
The test host’s package resolution does not add filesystem discovery
to `caldril-index index`. It assumes case-sensitive paths and implements a
subset of package version ranges. JavaScript, JSDoc, editor-order
queries and malformed input remain sources of differences. Neither
JavaScript emit nor declaration emit is measured. The separate
compilation safety probe exercises the Caldril module boundary.
