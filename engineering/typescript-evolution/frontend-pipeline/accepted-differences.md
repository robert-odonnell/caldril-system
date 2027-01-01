# Accepted measurement limits

These entries apply only to the comparison at TypeScript
`502a981024b79219b447ed5f376a529df50118e3`. They grant no exception
to the checker, to the profile or to the zero-module safety target.

## Eight local modules under §6

Keep the [documented §6 refinements](policy-review.md#eight-exercism-modules-rejected-by-the-pin)
for regular expressions and generic arrays. The raw check still counts
the eight current Exercism modules that the pinned TypeScript compiler
rejects under the same settings. Seven depend on known regular-expression
flags or captures. One depends on `Array.isArray` testing the declared
array arm of a generic union. These facts are unavailable through the
fallback library signatures alone. The target stays zero. No exemption
applies to a code, construct, project or later build.

## Finite indexed access after the pin

**Decision.** Keep the post-pin correction for finite indexed access.
Caldril accepts the two member reads that the pin rejects. Continue to
count the omissions in all four fixture configurations and in the
fixed-settings probe. There is no safety exemption. A module from
this program would count against the zero target.

`compiler/deepIndexedAccessChainConstraintCheckOrder.ts` remains in
all scores. The pinned compiler reports TS2339 at `x.b` and `y.b` when
a signature comparison first evaluates a ten-level indexed access.
`Box` declares both `a: Box` and `b: string`. Removing the comparison,
moving it below the function or shortening the chain to nine removes
both errors. The result was the same under the fixture options, under
Caldril's settings with upstream libraries and with Caldril's declarations.

[Microsoft's subsequent fix for #65555](https://github.com/microsoft/TypeScript/commit/091247c9f5f35a82a02699f2725d6b469c0ab1bf)
removed all four error baselines. Caldril already uses that correction
in `Checker.TypeNodes.cs`. Descending through a finite chain revisits
the same recursion identity with decreasing type IDs. It still reaches
the declared constraint. Expanding instantiations remain bounded.

Seventeen variants exercised depth, check order and member existence.
The original produced no module. In the negative controls, replacing
`b` with an undeclared member retained TS2339 at both uses.
`NativeSafetyTests.DeepFiniteConstraintsStillRejectUnknownMembers`
checks the valid and invalid forms at depths 9, 10 and 11.
This explains one silent project under the fixed options. No diagnostic,
location or project is filtered from the comparison or the safety check.

## Published types

No accepted limit remains on a published `.types` row. All seven
initial timeouts finished with a 600-second native limit per fixture.
The audit counts repeated sections and historical copies exactly as
in the upstream inventory.

| Retried fixture | Published rows | Result |
| --- | ---: | --- |
| `compiler/crossProductUnionIntersectionRepeatedPropDeclarationsNoOOM1.ts` | 216 | Exact |
| `compiler/inferFromTypeArgumentsNoInfiniteRecursion.ts` | 17 | Exact |
| `compiler/instantiationCountSharedCheckOrder.ts` | 10 | Exact |
| `compiler/instantiationLimitsCheckOrder.ts` | 7 | Exact |
| `compiler/relationComplexityError.ts` | 95 | Exact |
| `compiler/relationComplexitySharedCheckOrder.ts` | 68 | Exact |
| `compiler/templateLiteralTypeExcessiveLength.ts` | 10 | Exact |

## Supplemental native resource limits

The four stress fixtures below request `@noTypesAndSymbols` and have
no published `.types` files. The additional native fact collection
timed out. They contribute no matches to the paired checker comparison.
This limit applies to the supplemental probing workload. It does not
establish that an ordinary TypeScript build would time out.

The separate [source-only safety replay](checker-comparison.md#recovered-sources-and-the-pin-decision)
recovered three TypeScript inputs from this group. Caldril reached its own
resource limits on `binderBinaryExpressionStress.ts` and
`declarationEmitOversizedCachedType.ts`. Native rejected
`declarationEmitPrivatePromiseLikeInterface.ts` and Caldril stopped before
lowering. The fourth input contains JavaScript.

- `compiler/binderBinaryExpressionStress.ts`
- `compiler/binderBinaryExpressionStressJs.ts`
- `compiler/declarationEmitOversizedCachedType.ts`
- `compiler/declarationEmitPrivatePromiseLikeInterface.ts`

## Unavailable fixture configurations

The pinned test harness rejected options in these 29 fixtures before
constructing a comparable program. This group has no published
`.types` rows. The comparison preserves each failure as a status
record. It never substitutes an option or assumes the program passes.
A fixture may fail before configuration expansion or contain more than
one unavailable configuration.

The fixed-settings probe separately recovered 26 of these 29 source
sets. `moduleNoneDynamicImport.ts` also contains JavaScript. The two
`requireOfJsonFile` fixtures contain JSON. Those three are outside
the TypeScript-only safety population.

- `compiler/alwaysStrictNoImplicitUseStrict.ts`
- `compiler/excessPropertyErrorsSuppressed.ts`
- `compiler/keyofDoesntContainSymbols.ts`
- `compiler/lateBoundConstraintTypeChecksCorrectly.ts`
- `compiler/mappedTypeUnionConstraintInferences.ts`
- `compiler/moduleNoneDynamicImport.ts`
- `compiler/moduleNoneErrors.ts`
- `compiler/noCrashWithVerbatimModuleSyntaxAndImportsNotUsedAsValues.ts`
- `compiler/noErrorUsingImportExportModuleAugmentationInDeclarationFile1.ts`
- `compiler/noErrorUsingImportExportModuleAugmentationInDeclarationFile2.ts`
- `compiler/noErrorUsingImportExportModuleAugmentationInDeclarationFile3.ts`
- `compiler/noImplicitAnyIndexingSuppressed.ts`
- `compiler/noImplicitUseStrict_commonjs.ts`
- `compiler/noImplicitUseStrict_es6.ts`
- `compiler/noImplicitUseStrict_system.ts`
- `compiler/noImplicitUseStrict_umd.ts`
- `compiler/noStrictGenericChecks.ts`
- `compiler/parameterInitializerBeforeDestructuringEmit.ts`
- `compiler/preserveUnusedImports.ts`
- `compiler/requireOfJsonFileWithModuleEmitNone.ts`
- `compiler/requireOfJsonFileWithModuleNodeResolutionEmitNone.ts`
- `conformance/externalModules/typeOnly/importsNotUsedAsValues_error.ts`
- `conformance/externalModules/typeOnly/preserveValueImports.ts`
- `conformance/externalModules/typeOnly/preserveValueImports_errors.ts`
- `conformance/externalModules/typeOnly/preserveValueImports_importsNotUsedAsValues.ts`
- `conformance/externalModules/typeOnly/preserveValueImports_mixedImports.ts`
- `conformance/externalModules/typeOnly/preserveValueImports_module.ts`
- `conformance/externalModules/verbatimModuleSyntaxCompat.ts`
- `conformance/types/nonPrimitive/nonPrimitiveIndexingWithForInSupressError.ts`
