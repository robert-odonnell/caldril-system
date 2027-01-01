[CmdletBinding()]
param(
    # Directory for the .nupkg (default: .scratch/hosting/package).
    [string] $Output
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Packs Caldril.Hosting as a NuGet package carrying the caldril_host in bin/
# (scripts/package/build) under runtimes/<rid>/native, versioned <Host ABI major.minor>.<patch>-g<caldril-vm commit>;
# refuses a modified caldril-vm tree.
$root = Get-RillRoot
if (-not $Output) { $Output = Join-Path $root '.scratch/hosting/package' }
$arguments = @('pack', 'Caldril.Hosting/Caldril.Hosting.csproj', '--configuration', 'Release', '--output', $Output)
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path $root 'components/caldril-vm/hosting/dotnet')
