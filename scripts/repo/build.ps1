[CmdletBinding()]
param(
    # Configuration of the packaged toolchain in bin/ and the browser bundle (default: release).
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release',

    # Leave the browser bundle out.
    [switch] $SkipWasm
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Everything a developer builds: the VM's Debug build (the tests' pinned VM),
# rdpg, the compiler and the hosting library, the packaged toolchain in bin/,
# and the browser bundle in bin/wasm (which must follow the bin/ build).
foreach ($step in @(
        @{ Script = 'vm/build.ps1'; Parameters = @{ Config = 'debug' } },
        @{ Script = 'rdpg/build.ps1'; Parameters = @{} },
        @{ Script = 'compiler/build.ps1'; Parameters = @{} },
        @{ Script = 'hosting/build.ps1'; Parameters = @{} },
        @{ Script = 'package/build.ps1'; Parameters = @{ Config = $Config } })) {
    $path = Join-Path $PSScriptRoot '..' $step.Script
    $parameters = $step.Parameters
    Write-Host "> $path $(($parameters.GetEnumerator() | ForEach-Object { "-$($_.Key) $($_.Value)" }) -join ' ')"
    & $path @parameters
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
if (-not $SkipWasm) {
    $path = Join-Path $PSScriptRoot '..' 'wasm/build.ps1'
    Write-Host "> $path -Config $Config"
    & $path -Config $Config
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
