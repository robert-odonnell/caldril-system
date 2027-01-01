[CmdletBinding()]
param(
    [string] $InputFile,
    [string] $Root,
    [switch] $Strict,
    [string] $Out
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')
$repositoryRoot = Get-RillRoot

if (-not $InputFile -or -not $Out) { throw '-InputFile and -Out are required' }
$reference = Join-Path $repositoryRoot 'components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck/reference'
Invoke-Logged -FilePath 'npm' -Arguments @('ci', '--prefix', $reference)
$scratch = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString())
[void] [IO.Directory]::CreateDirectory($scratch)
try {
    $compared = Join-Path $scratch 'compared.jsonl'
    $elaborated = Join-Path $scratch 'elaborated.jsonl'
    $comparison = @((Join-Path $reference 'compare.mjs'), $InputFile, $compared)
    if ($Root) { $comparison += @('--root', $Root) }
    Write-Host "> node $($comparison -join ' ')"
    & node @comparison
    $referenceStatus = $LASTEXITCODE
    if ($referenceStatus -gt 1) { exit $referenceStatus }
    $arguments = @('run', '--project', (Join-Path $repositoryRoot 'components/caldril-compiler/src/csharp/tools/RdpgParserInspector.TypeScript'), '--', $compared, $elaborated)
    Write-Host "> dotnet $($arguments -join ' ')"
    & dotnet @arguments
    $status = $LASTEXITCODE
    if ($status -gt 1) { exit $status }
    Invoke-Logged -FilePath 'node' -Arguments @((Join-Path $reference 'compact.mjs'), $elaborated, $Out)
    $status = [Math]::Max($status, $referenceStatus)
    # Exit 1 from either stage means discrepancies or elaboration diagnostics were
    # recorded: the run's findings, not a failure, unless -Strict asks for that.
    if ($status -eq 1 -and -not $Strict) {
        Write-Host "Findings recorded in $Out (discrepancies or elaboration diagnostics; not an error)."
        $status = 0
    }
    exit $status
}
finally { Remove-Item -LiteralPath $scratch -Recurse -Force }
