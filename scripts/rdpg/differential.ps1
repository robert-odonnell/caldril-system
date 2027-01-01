[CmdletBinding()]
param(
    [string] $Typescript,
    [string] $Work,
    [string] $Oracle,
    [switch] $Update
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')
$repositoryRoot = Get-RillRoot
$tool = Join-Path $repositoryRoot 'components/caldril-rdpg/tools/RdpgParserInspector'
$harness = Join-Path $repositoryRoot 'components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck'

# The differential gate against the pinned TypeScript Go parser. It needs a
# microsoft/TypeScript checkout at the pinned commit and Go 1.27 or a built
# tsoracle; without them it reports UNAVAILABLE and exits 3.
if (-not $Typescript -or -not $Work) {
    Write-Host 'UNAVAILABLE: -Typescript <checkout> and -Work <directory> are required.'
    Write-Host "rdpg.differential was not run. See $harness/reference-go/README.md."
    exit 3
}
Write-Host "> dotnet build $tool --nologo -v q"
& dotnet build $tool --nologo -v q
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$arguments = @((Join-Path $harness 'reference-go/differential.mjs'), '--typescript', $Typescript, '--work', $Work,
    '--inspector', (Join-Path $tool 'bin/Debug/net10.0/RdpgParserInspector.dll'))
if ($Oracle) { $arguments += @('--oracle', $Oracle) }
if ($Update) { $arguments += '--update' }
Write-Host "> node $($arguments -join ' ')"
& node @arguments
exit $LASTEXITCODE
