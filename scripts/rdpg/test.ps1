[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    # A dotnet test --filter expression, e.g. FullyQualifiedName~Lexer.
    [string] $Filter,

    # Test the existing build without restoring or building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Rdpg.Framework.Tests (net48) runs on Windows only.
$arguments = @('test', 'Rdpg.sln', '--configuration', (ConvertTo-CMakeConfiguration $Config), '--nologo')
if ($NoBuild) { $arguments += @('--no-build', '--no-restore') }
if ($Filter) { $arguments += @('--filter', $Filter) }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-rdpg')
