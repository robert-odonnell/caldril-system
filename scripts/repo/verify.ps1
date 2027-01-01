[CmdletBinding()]
param(
    # Also build the browser bundle with its portable tests and run the browser tests.
    [switch] $WithWasm
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The clean-clone gate: the VM and .NET
# test suites, the packaged build and the packaged examples
# (eng/verify-windows.ps1 on Windows, eng/verify-linux.sh on Linux).
if ($IsWindows) {
    Invoke-EngScript -Name 'verify-windows.ps1'
}
else {
    Invoke-EngShell -Name 'verify-linux.sh'
}

if ($WithWasm) {
    & (Join-Path $PSScriptRoot '..' 'wasm/build.ps1') -Test
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
    & (Join-Path $PSScriptRoot '..' 'wasm/test.ps1')
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
