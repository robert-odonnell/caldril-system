[CmdletBinding()]
param(
    # Build the compiler, native toolchain and browser bundle before testing.
    [switch] $Build
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))

if ($Build) {
    if ($IsWindows) {
        & (Join-Path $PSScriptRoot 'build-windows.ps1')
    }
    else {
        & bash (Join-Path $PSScriptRoot 'build-linux.sh')
        if ($LASTEXITCODE -ne 0) { throw "eng/build-linux.sh failed (exit $LASTEXITCODE)." }
    }
    # metadata-conformance.test.mjs drives the Debug VM build's ABI conformance client.
    & (Join-Path $repositoryRoot 'scripts/vm/build.ps1') -Target rill_host_conformance
    & (Join-Path $PSScriptRoot 'build-wasm.ps1') -Test
    if ($LASTEXITCODE -ne 0) { throw "eng/build-wasm.ps1 failed (exit $LASTEXITCODE)." }
}

Push-Location $repositoryRoot
try {
    & node --test components/caldril-vm/tests/browser/typescript-compiler.test.mjs components/caldril-compiler/tests/browser/runtime-library-alone.test.mjs components/caldril-compiler/tests/browser/compile-options.test.mjs components/caldril-compiler/tests/browser/prepare-typescript.test.mjs components/caldril-vm/tests/browser/constructor-capture.test.mjs components/caldril-vm/tests/browser/module-files-wasm.test.mjs components/caldril-vm/tests/browser/native-isolates-wasm.test.mjs components/caldril-vm/tests/browser/async-faults-wasm.test.mjs components/caldril-vm/tests/browser/trap-details-wasm.test.mjs components/caldril-vm/tests/browser/service-bridge.test.mjs components/caldril-vm/tests/browser/service-wasm.test.mjs components/caldril-vm/tests/browser/native-service-wasm.test.mjs components/caldril-vm/tests/browser/filesystem-wasm.test.mjs components/caldril-vm/tests/browser/node-host-wasm.test.mjs components/caldril-vm/tests/browser/json-intrinsic-wasm.test.mjs components/caldril-vm/tests/browser/regex-wasm.test.mjs components/caldril-vm/tests/browser/open-intrinsics-wasm.test.mjs components/caldril-vm/tests/browser/math-wasm.test.mjs components/caldril-vm/tests/browser/isolate-heap-quota-wasm.test.mjs components/caldril-vm/tests/browser/isolate-provenance-wasm.test.mjs components/caldril-vm/tests/browser/allow-wasm.test.mjs components/caldril-vm/tests/browser/hardening-wasm.test.mjs components/caldril-vm/tests/browser/metering-wasm.test.mjs components/caldril-vm/tests/browser/host-result-assertions.test.mjs components/caldril-vm/tests/browser/metadata-conformance.test.mjs components/caldril-vm/tests/browser/demo-grants.test.mjs
    if ($LASTEXITCODE -ne 0) {
        throw "Browser service tests failed (exit $LASTEXITCODE). Use -Build to rebuild their prerequisites."
    }
}
finally {
    Pop-Location
}
