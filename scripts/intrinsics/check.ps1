[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Fails when a copy of the declared intrinsic table, caldril-contracts/intrinsics.json,
# differs from what the table gives (scripts/intrinsics/generate.cs).
Assert-Command -Name 'dotnet' -Hint 'Install the .NET 10 SDK.'
Invoke-Logged -FilePath 'dotnet' -Arguments @('run', (Join-Path (Get-RillRoot) 'scripts/intrinsics/generate.cs'), '--', '--root', (Get-RillRoot), '--check')
