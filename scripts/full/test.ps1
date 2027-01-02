[CmdletBinding()]
param(
    # Only so many programs, selected from every form (default: every program).
    [int] $Count,

    # Options of caldril-compile for the programs, in one text, e.g. '--level 4 --called-only'; the test suites compile with their own.
    [string] $CompilerOptions,

    # Where to write the logs and answers (default: a temporary directory).
    [string] $Out,

    # How many processors to use (default: half of them).
    [int] $Cores,

    # Test the existing builds.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Every generated program, the HIL and VM tests and the front-end suite (scripts/full/test.mjs).
Assert-Command 'node' 'Install Node 24.'
$coreCount = Get-CoreCount $Cores
if (-not $NoBuild) {
    $env:CMAKE_BUILD_PARALLEL_LEVEL = "$coreCount"
    $env:MSBUILDDISABLENODEREUSE = '1'
    & (Join-Path $PSScriptRoot '../package/build.ps1') -Config release
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & (Join-Path $PSScriptRoot '../vm/build.ps1') -Config release -Tools
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & (Join-Path $PSScriptRoot '../compiler/build.ps1') -Config release
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
$arguments = @((Join-Path $PSScriptRoot 'test.mjs'), '--cores', "$coreCount")
if ($Count) { $arguments += @('--count', "$Count") }
if ($CompilerOptions) { $arguments += "--compiler-options=$CompilerOptions" }
if ($Out) { $arguments += @('--out', $Out) }
Invoke-Logged -FilePath 'node' -Arguments $arguments
