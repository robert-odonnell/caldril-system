[CmdletBinding()]
param(
    [ValidateSet('source', 'module')] [string] $Target = 'source',
    [int] $Iterations = 1000,
    [int] $Seed = 1,
    [string] $Output,
    [ValidateSet('2', '3', '4')] [string] $Level = '4'
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')
$root = Get-RillRoot
if (-not $Output) { $Output = Join-Path $root 'artifacts/compiler-fuzz' }
Invoke-Logged -FilePath 'dotnet' -Arguments @('run', '--project', (Join-Path $root 'components/caldril-compiler/fuzz/Caldril.Compiler.Fuzz'), '--configuration', 'Release', '--', (Join-Path $root 'components/caldril-compiler'), $Target, $Iterations, $Seed, $Output, $Level)
