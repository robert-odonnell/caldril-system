[CmdletBinding()]
param()
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../lib/common.ps1')
Invoke-Logged -FilePath 'node' -Arguments @((Join-Path $PSScriptRoot 'weekly.mjs'))
