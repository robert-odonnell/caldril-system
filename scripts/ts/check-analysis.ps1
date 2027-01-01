[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Upstream,
    [Parameter(Mandatory)] [string] $Tsc,
    [string] $IndexTool
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$tools = Join-Path (Get-RillRoot) 'components/caldril-compiler/src/csharp/tools'
$check = Join-Path $tools 'TypeScriptGrammarCheck/reference-go/check-analysis.mjs'
if (!$IndexTool) { $IndexTool = Join-Path $tools 'caldril-index/bin/Debug/net10.0/caldril-index.dll' }
Invoke-Logged -FilePath 'node' -Arguments @($check, $Upstream, $Tsc, $IndexTool)
