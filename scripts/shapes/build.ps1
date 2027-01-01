[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$shapes = Join-Path (Get-RillRoot) 'components/caldril-shapes'
Invoke-Logged -FilePath 'dotnet' -Arguments @('build', 'Caldril.Shapes.slnx', '--configuration', (ConvertTo-CMakeConfiguration $Config), '--nologo') -WorkingDirectory $shapes
