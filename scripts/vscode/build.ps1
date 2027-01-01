[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

Assert-Command 'npm' 'Install Node 24 (https://nodejs.org).'
$extension = Join-Path (Get-RillRoot) 'components/caldril-compiler/editors/vscode'
Invoke-Logged -FilePath 'npm' -Arguments @('ci') -WorkingDirectory $extension
Invoke-Logged -FilePath 'npm' -Arguments @('run', 'compile') -WorkingDirectory $extension
