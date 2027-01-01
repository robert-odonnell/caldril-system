[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Writes every copy of the declared intrinsic table, caldril-contracts/intrinsics.json
# (scripts/intrinsics/generate.cs; engineering/intrinsic-table-design.html).
Assert-Command -Name 'dotnet' -Hint 'Install the .NET 10 SDK.'
Invoke-Logged -FilePath 'dotnet' -Arguments @('run', (Join-Path (Get-RillRoot) 'scripts/intrinsics/generate.cs'), '--', '--root', (Get-RillRoot))
