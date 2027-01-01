[CmdletBinding()]
param(
    # Directory for the .vsix (default: artifacts/packages).
    [string] $Output
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

Assert-Command 'npm' 'Install Node 24 (https://nodejs.org).'
$root = Get-RillRoot
if (-not $Output) { $Output = Join-Path $root 'artifacts/packages' }
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
[void] [IO.Directory]::CreateDirectory($Output)
$extension = Join-Path $root 'components/caldril-compiler/editors/vscode'
Invoke-Logged -FilePath 'npm' -Arguments @('ci') -WorkingDirectory $extension
$version = (Get-Content -Raw (Join-Path $extension 'package.json') | ConvertFrom-Json).version
# vsce compiles the extension first (vscode:prepublish). Node runs it directly: npm.ps1 handles '--' unreliably.
Invoke-Logged -FilePath 'node' -Arguments @('node_modules/@vscode/vsce/vsce', 'package', '--allow-missing-repository', '--out', (Join-Path $Output "caldril-$version.vsix")) -WorkingDirectory $extension
