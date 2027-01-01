[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$hosting = Join-Path (Get-RillRoot) 'components/caldril-vm/hosting/dotnet'
Invoke-Logged -FilePath 'dotnet' -Arguments @('restore', 'Caldril.Hosting.slnx') -WorkingDirectory $hosting
Invoke-Logged -FilePath 'dotnet' -Arguments @('build', 'Caldril.Hosting.slnx', '--configuration', (ConvertTo-CMakeConfiguration $Config), '--no-restore') -WorkingDirectory $hosting
