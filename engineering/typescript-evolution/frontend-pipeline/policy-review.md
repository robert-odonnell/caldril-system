# Which TypeScript profile rules block projects?

**No new allowance is ready for a decision.** The three previously approved
forms have positive examples, but their full-project checker controls
still fail. This review changes no profile rule. [The compiler comparison](checker-comparison.md#full-safety-sweep)
tracks the separate question of whether native-rejected code produced
a module.

The reruns checked the same 188 upstream inputs at `5fef05cc` and 167
local inputs at `24964c6f`. [Safety checks](#calibration-and-the-safety-precondition)
still fail on **49 of 188**. The same seven local modules
still count against the zero target. The upstream ranking uses the
earlier full replay at `3382e4e5`.

## What counts

A project enters the ranking only when the pinned TypeScript compiler
accepts it under Caldril’s settings, the raw checker and project diagnostics
are both observed and clean, and Caldril refuses it solely as `OutOfProfile`.
Repeated uses of the same rule count once. Separate records track
`NotBuiltYet`, mixed reasons, missing checker errors, compiler failures
and limits. A program with a missing observation cannot become a
policy example.

A sole blocker is the only **observed** rule on a project. Removing
it could expose another restriction or an unsupported lowering. The
counts cannot predict how many programs would produce a module.
The report groups messages with different names, types and spans by
the rule that produced them. It leaves an inseparable combined
assignability diagnostic unranked.

| Sample | Distinct projects | Eligible | Exactly one rule | Exactly two rules |
| --- | ---: | ---: | ---: | ---: |
| Current Exercism | 113 | 0 | 0 | 0 |
| Original Exercism variants | 52 | 17 | 11 | 5 |
| Upstream TypeScript | 11,930 | 1,605 | 1,012 | 370 |

The [ranked rules](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/policy-rules.csv) sort first by sole blockers in
each local sample, then by upstream sole blockers. The exercise and its
original version never form a combined score. The present column counts
appearances in ranked projects, including projects with other rules.
Ties use rule name. The usage labels are judgements about ordinary
application code, legacy JavaScript patterns, declarations or specialized
behavior. The TypeScript conformance suite deliberately overrepresents
edge cases. None of these counts estimates adoption.

## Evidence from local code

The largest local signal is using a non-boolean value in a condition.
This is ordinary TypeScript. It was the only rule on four original
solutions, `allergies`, `raindrops`, `rectangles` and
`variable-length-quantity`. Seven other rules were sole blockers once
each. These included logical operators, unary `!`, definite assignment,
a dictionary key, a type assertion, regular-expression flags and
ordinary loose equality. The latter compares `sum == input` in
`armstrong-numbers`. Neither operand is a null literal.

Exactly two rules blocked each of five originals. Each pair occurred once.

| Original solution | First rule | Second rule |
| --- | --- | --- |
| `dnd-character` | Deterministic randomness | Default sort order |
| `protein-translation` | Boolean conditions | Boolean operands of logical operators |
| `pythagorean-triplet` | Boolean operand of `!` | Boolean operands of logical operators |
| `robot-name` | Definite assignment on fields | Deterministic randomness |
| `yacht` | Dictionary keys | Spreading dictionaries |

The remaining original, `all-your-base`, uses all three boolean forms.
Their recurrence suggests a shared design question. Establishing whether
any change is safe requires testing affected negative programs first.

The current solutions have already been adapted. Zero eligible projects
does not mean all 113 compile. Of the 113, 108 produced modules and five
stopped. The original variants produced three modules. These probes
check compilation only, without running exercise tests. The Exercism
sources come from the compiler checkout’s `Exercism` manifests, based
on exercism/typescript `73ab2c1b210431092f5a45683a96e2d3fb3012d1`.

## Evidence from upstream fixtures

| Rule | Sole blocker | Present | Reading |
| --- | ---: | ---: | --- |
| `var` | 519 | 908 | Legacy code, common in older suites |
| `declare-value` | 184 | 538 | Declaration authoring and stubbed examples |
| `any` | 116 | 416 | Ordinary syntax with a direct safety cost |
| `function-properties` | 14 | 25 | Specialized callable objects |
| `boolean-condition` | 11 | 34 | Ordinary control flow |

The [pair ranking](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/policy-pairs.csv) includes only projects blocked by
exactly those two distinct rules. The most frequent combinations are
dominated by declaration and legacy syntax.

| First rule | Second rule | Projects |
| --- | --- | ---: |
| `declare-value` | `var` | 61 |
| `any` | `var` | 55 |
| `any` | `declare-value` | 51 |
| `object-accessor` | `var` | 13 |
| `array-hole` | `var` | 10 |

## Calibration and the safety precondition

The pinned parser walked every input, including inputs that never
reached a profile refusal. It identified an import type by its AST
node, unary `void` by its expression node and `==` or `!=` with a
literal null operand on either side. Parentheses are transparent.
Neither `import type { X }` nor the type `void` qualifies. Exact spans
separate null comparisons from other uses of loose equality in the
same file. None of the three forms appeared in the Exercism inputs.

| Approved form | Upstream projects with syntax | Present in policy ranking | Sole blocker | Missing checker errors, projects | Incomplete checks | Projects failing either check |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Unary `void` | 81 | 12 | 2 | 3 | 20 | 22 |
| Import types | 71 | 6 | 1 | 3 | 11 | 13 |
| `== null` and `!= null` | 36 | 1 | 0 | 2 | 12 | 14 |

The one import-only program was
`allowImportingTypesDtsExtension.ts`. The two `void` examples were
`parserVoidExpression1.ts` and
`forLoopWithDestructuringDoesNotElideFollowingStatement.ts`.
The null comparison in `typePredicatesOptionalChaining3.ts` also
encountered `declare`. This sample gives little evidence about the
usefulness of that allowance. Include actual consuming code when
revisiting it.

[The gate results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/policy-gate.csv) cover 188 distinct projects with
these constructs. Native rejected 119 semantically and 26 syntactically,
and accepted 43. The raw checker covered all native semantic diagnostics
in 111 and only some in eight. It was silent on none of those 119.
The 43 incomplete checks include all 26 syntax cases and 17 other
limits. Two incomplete inputs also had missing checker errors. That
leaves **49 distinct failing projects**. Four projects with null comparisons now have full raw coverage, but
remain incomplete. At the previous checkpoint the checker caught TS2591
on two import-type projects and TS2353 on a destructuring example that
uses unary `void`. Another project, `importAliasInModuleAugmentation.ts`,
now reports TS2591 but still misses TS2667. The checker also
missed TS2536 on `unknownControlFlow.ts` and TS18047 and TS18048 on
`nonPrimitiveStrictNull.ts`. The full project can contain unrelated
errors. A failure requires investigation, and does not establish that
the proposed allowance caused the mismatch.

All 38 previously isolated negative controls in this selection passed
at the previous full checkpoint. Six previous targets had no successful isolation.
That evidence cannot override a failed full-project check. A new
allowance requires both a useful case and coverage of every error its
refusal might mask. No rule outside the calibrated three has passed
such a review here.

For planning, the [remaining single rules](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/policy-rules-after-approvals.csv)
and [remaining pairs](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/policy-pairs-after-approvals.csv) subtract just
the reported sites covered by the three approvals. These are hypothetical
counts. Neither profile enforcement nor lowering was disabled.

## Eight Exercism modules rejected by the pin

**Target zero, observed eight.** [The local results](https://github.com/robert-odonnell/caldril-system/blob/frontend-pipeline-series/engineering/typescript-evolution/frontend-pipeline/local-safety.csv)
keep all eight in the safety metric. `alphametics` joined the seven earlier cases once
the generator fix let it compile. These programs rely on documented
[§6 typing rules](../phase-3/03-profile.html) that are more precise
than the declaration signatures available to native TypeScript. The decision for this pin is to keep §6 unchanged, count all eight
and investigate any new case. This is a decision about the typing
rules. No fixture or diagnostic is excluded from the safety check.

| Projects | Native errors | Caldril’s compile-time rule |
| --- | --- | --- |
| `accumulate`, `alphametics`, `word-count` | TS2345 × 4, TS18048 × 2 | A literal split separator without captures yields `string[]`. The fallback declaration also permits undefined entries. |
| `acronym`, `crypto-square`, `wordy` | TS2322 × 2, TS2769, TS2345 × 3 | A known global match returns whole matches as `string[] \| null`. The declaration covers other patterns too. |
| `run-length-encoding` | TS2339, TS2345 | A known replacement pattern supplies two capture parameters of type `string \| undefined`. The callback asserts their presence. |
| `flatten-array` | TS2345 | For `A \| A[]` the runtime tests the declared array alternative. The native predicate retains a deferred `Extract<A, readonly unknown[]>` alternative. |

### Why the raw target stays out of reach on this sample

For example, `"hello world".split(/\s/)` uses a separator without a
capture group. Every piece is a string. Native TypeScript sees a
`RegExp` parameter, and the library has to describe patterns with
optional captures too. Those can insert `undefined` into the result.
Declaring every split to return `string[]` would lose that protection.
Likewise, a `RegExp` type alone cannot tell the checker whether a
pattern has the global flag or how many captures a replacement callback
will receive.

The `flatten-array` case has a different cause. The profile’s array test uses
an element-type witness available to the Caldril VM. TypeScript narrows
through the declared type predicate. For an unconstrained type parameter
`A`, the predicate cannot rule out that `A` itself denotes an array.
The profile explicitly tests only the array alternatives named by
the union.

With the current declaration signatures, unmodified native reference,
unchanged sources and §6 semantics, the eight modules keep the raw
result above zero. Refusing these programs would remove documented
Caldril behavior. Weakening the fallback types would stop detecting
errors elsewhere. A second comparison supplied with independently
verified runtime facts could test those refinements, but it would
answer a different question.

The analysis API uses the selected declarations. Compilation applies
`KnownRegexResult` and `RegexReplacerContext` in `Checker.Regex.cs`,
and `NarrowTypeByCallExpression` in `Checker.Flow.cs`. The corresponding
controls are in `AnalysisLibrarySemanticsTests`, `RegexTests`,
`ExercismGapTests` and `ReadonlyArrayParameterTests`. The local
safety command continues to return a failing status for this sample.
The eight examples explain the observed differences. They do not prove
runtime correctness for arbitrary regular expressions or generic arrays.
