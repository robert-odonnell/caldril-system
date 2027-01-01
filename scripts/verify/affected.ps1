[CmdletBinding()]
param([string] $Base, [switch] $Everyday, [switch] $All, [switch] $List, [string] $Merge)
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '../lib/common.ps1')
$arguments = @((Join-Path $PSScriptRoot 'affected.mjs'))
if ($Base) { $arguments += @('--base', $Base) }
if ($Everyday) { $arguments += '--everyday' }
if ($All) { $arguments += '--all' }
if ($List) { $arguments += '--list' }
if ($Merge) { $arguments += @('--merge', $Merge) }
Invoke-Logged -FilePath 'node' -Arguments $arguments
