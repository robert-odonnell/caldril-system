[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$rdpg = Join-Path (Get-RillRoot) 'components/caldril-rdpg'
$configuration = ConvertTo-CMakeConfiguration $Config
Invoke-Logged -FilePath 'dotnet' -Arguments @('build', 'Rdpg.sln', '--configuration', $configuration, '--nologo') -WorkingDirectory $rdpg
