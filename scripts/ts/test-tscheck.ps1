[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$suite = Join-Path (Get-RillRoot) 'components/caldril-compiler/src/csharp/tools/TypeScriptGrammarCheck/reference-go/tscheck'
$python = if ($IsWindows) { 'python' } else { 'python3' }
Invoke-Logged -FilePath $python -Arguments @('-B', '-m', 'unittest', 'discover', '-s', $suite, '-p', 'test_*.py')
