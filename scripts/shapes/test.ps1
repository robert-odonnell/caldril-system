[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release',

    # Run the extended profile.
    [switch] $Extended,

    # The seed of the generated cases.
    [string] $Seed,

    # Test the existing build without restoring or building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$arguments = @('run', '--project', 'Caldril.Shapes.Tests', '--configuration', (ConvertTo-CMakeConfiguration $Config))
if ($NoBuild) { $arguments += '--no-build' }
$arguments += '--'
if ($Extended) { $arguments += '--extended' }
if ($Seed) { $arguments += @('--seed', $Seed) }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-shapes')
