[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    # A dotnet test --filter expression, e.g. FullyQualifiedName~ServiceWire.
    [string] $Filter,

    # Test the existing build without restoring or building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The Greeter example drives the packaged caldril-compile and caldril_host from bin/
# (scripts/package/build) and skips when they are absent.
$arguments = @('test', 'Caldril.Hosting.slnx', '--configuration', (ConvertTo-CMakeConfiguration $Config))
if ($NoBuild) { $arguments += @('--no-build', '--no-restore') }
if ($Filter) { $arguments += @('--filter', $Filter) }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-vm/hosting/dotnet')
