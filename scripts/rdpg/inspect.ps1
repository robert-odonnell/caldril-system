[CmdletBinding()]
param(
    [string] $Grammar,
    [string[]] $Corpus,
    [string[]] $Pattern,
    [string] $Root,
    [switch] $Summary,
    [switch] $Strict,
    [string] $Out
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')
$repositoryRoot = Get-RillRoot

if (-not $Grammar -or -not $Corpus) { throw '-Grammar and -Corpus are required' }
$arguments = @('run', '--project', (Join-Path $repositoryRoot 'components/caldril-rdpg/tools/RdpgParserInspector'), '--', '--grammar', $Grammar)
# The inspector compiles this C# file. Only use the repository's own lexer.
$compiler = Join-Path $repositoryRoot 'components/caldril-compiler'
if ((Convert-Path -LiteralPath $Grammar) -eq (Join-Path $compiler 'grammar/TypeScript.ebnf')) {
    $arguments += @('--lexer-partial', (Join-Path $compiler 'src/csharp/Caldril.TypeScript.Frontend/Syntax/TypeScriptLexer.TokenRules.cs'))
}
foreach ($item in $Pattern) { $arguments += @('--pattern', $item) }
if ($Root) { $arguments += @('--root', $Root) }
if ($Out) { $arguments += @('--out', $Out) }
if ($Summary) { $arguments += '--summary' }
$arguments += $Corpus
# The inspector exits 1 when it records parse failures. Those are the run's
# findings, not a failure of the command, unless -Strict asks for that.
Write-Host "> dotnet $($arguments -join ' ')"
& dotnet @arguments
$status = $LASTEXITCODE
if ($status -eq 1 -and -not $Strict) {
    Write-Host 'Parse failures recorded in the output (findings, not an error).'
    $status = 0
}
exit $status
