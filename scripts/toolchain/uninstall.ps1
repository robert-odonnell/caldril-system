[CmdletBinding()]
param(
    [string] $Prefix
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

if (-not $Prefix) {
    $Prefix = if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'Programs/Caldril' } else { Join-Path $HOME '.local' }
}
Invoke-Logged -FilePath 'node' -Arguments @((Join-Path $PSScriptRoot 'install.mjs'), 'uninstall', $Prefix)
