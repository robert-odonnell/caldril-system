[CmdletBinding()]
param(
    # Directory for the .nupkg files (default: bin/sdk/nuget).
    [string] $Output
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$arguments = @('msbuild', 'eng/PackCompiler.proj')
if ($Output) { $arguments += "-p:PackageOutputPath=$([IO.Path]::GetFullPath($Output))" }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-compiler')
