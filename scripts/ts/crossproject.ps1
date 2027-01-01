[CmdletBinding()]
param(
    # Run every cell (the daily tier), not only the slice.
    [switch] $Full,

    # Rewrite the baseline and the generated profile tables from the run (implies -Full).
    [switch] $Record,

    # Comma-separated construct ids: run only their cells.
    [string] $Constructs,

    # Test the existing build without restoring or building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The cross-project conformance matrix (CrossProjectMatrixTests;
# engineering/named-type-information-design.html, section 7). Without -Full it runs the slice.
$compiler = Join-Path (Get-RillRoot) 'components/caldril-compiler'
$filter = 'FullyQualifiedName~CrossProjectMatrixTests.TheSliceMatchesTheBaseline|FullyQualifiedName~CrossProjectMatrixTests.EveryCellHasACaseOrAReason'
if ($Full -or $Record -or $Constructs) {
    $filter = 'FullyQualifiedName~CrossProjectMatrixTests'
    $env:RILL_TEST_TIER = 'all'
}
if ($Record) { $env:RILL_TS_MATRIX_RECORD = '1' }
if ($Constructs) { $env:RILL_TS_MATRIX_CONSTRUCTS = $Constructs }
$arguments = @('test', 'tests/Caldril.TypeScript.Frontend.Tests/Caldril.TypeScript.Frontend.Tests.csproj', '--filter', $filter)
if ($NoBuild) { $arguments += @('--no-build', '--no-restore') }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory $compiler
