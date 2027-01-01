[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

if (-not $IsLinux) {
    throw 'The Emscripten host SDK is packaged on Linux only.'
}
Invoke-Logged -FilePath 'bash' -Arguments @((Join-Path $PSScriptRoot 'test.sh'))
