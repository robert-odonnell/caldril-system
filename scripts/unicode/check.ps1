[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

Assert-Command -Name 'dotnet' -Hint 'Install the .NET 10 SDK.'
Invoke-Logged -FilePath 'dotnet' -Arguments @('run', (Join-Path (Get-RillRoot) 'scripts/unicode/generate.cs'), '--', '--root', (Get-RillRoot), '--check')
