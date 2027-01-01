[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Upstream,
    [Parameter(Mandatory)] [string] $Native,
    [Parameter(Mandatory)] [string] $OutDir,
    [string] $Caldril,
    [string] $Filter,
    [string] $Std,
    [ValidateRange(1, [int]::MaxValue)] [int] $Jobs = 2,
    [ValidateRange(1, [int]::MaxValue)] [int] $Timeout = 600
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$compiler = Join-Path (Get-RillRoot) 'components/caldril-compiler'
$suite = Join-Path $compiler 'src/csharp/tools/TypeScriptGrammarCheck/reference-go/tscheck'
if (!$Caldril) { $Caldril = Join-Path $compiler 'tests/Caldril.TypeScript.Frontend.Tests/bin/Debug/net10.0/Caldril.TypeScript.Frontend.Tests.dll' }
$python = if ($IsWindows) { 'python' } else { 'python3' }
$selection = @($OutDir, '--upstream', $Upstream)
if ($Filter) { $selection += @('--filter', $Filter) }
$collect = @('-B', (Join-Path $suite 'collect.py')) + $selection + @('--jobs', "$Jobs", '--timeout', "$Timeout")
Invoke-Logged -FilePath $python -Arguments ($collect + @('--native', $Native))
Invoke-Logged -FilePath $python -Arguments ($collect + @('--caldril', $Caldril))
if ($Std) {
    $selection += @('--safety-native', $Native, '--safety-dll', $Caldril, '--std', $Std, '--safety-jobs', "$Jobs")
}
Invoke-Logged -FilePath $python -Arguments (@('-B', (Join-Path $suite 'compare.py')) + $selection)
