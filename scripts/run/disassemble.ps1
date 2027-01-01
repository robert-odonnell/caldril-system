[CmdletBinding()]
param(
    # The .rmod to disassemble.
    [Parameter(Mandatory)]
    [string] $Module
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$disassembler = Join-Path (Get-RillRoot) 'bin' (Get-ExecutableName 'caldril-disassemble')
if (-not (Test-Path -LiteralPath $disassembler -PathType Leaf)) {
    throw "'$disassembler' was not found. Build the packaged toolchain first (scripts/package/build.ps1)."
}
Invoke-Logged -FilePath $disassembler -Arguments @($Module)
