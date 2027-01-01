[CmdletBinding()]
param(
    # TCP port (default: 8080, or $env:PORT).
    [ValidateRange(1, 65535)]
    [int] $Port,

    # Interface to listen on (default: 127.0.0.1).
    [string] $Address,

    # Directory to serve (default: bin/wasm).
    [string] $Root
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

Assert-Command 'node' 'Install Node 24.'
$arguments = @((Join-Path (Get-RillRoot) 'eng/serve-wasm.mjs'))
if ($Port) { $arguments += @('--port', "$Port") }
if ($Address) { $arguments += @('--host', $Address) }
if ($Root) { $arguments += @('--root', $Root) }
Invoke-Logged -FilePath 'node' -Arguments $arguments -WorkingDirectory (Get-RillRoot)
