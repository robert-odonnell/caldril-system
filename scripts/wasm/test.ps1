[CmdletBinding()]
param(
    # Build the packaged toolchain, the Debug ABI conformance client and the browser bundle (with its portable tests) first.
    [switch] $Build
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The browser VM under Node: services, the file system, the Node host and
# f64 math parity against the native VM (eng/test-browser.ps1).
if ($IsWindows) {
    $parameters = @{}
    if ($Build) { $parameters.Build = $true }
    Invoke-EngScript -Name 'test-browser.ps1' -Parameters $parameters
}
else {
    $arguments = @()
    if ($Build) { $arguments += '--build' }
    Invoke-Logged -FilePath 'bash' -Arguments (@((Join-Path $PSScriptRoot 'test.sh')) + $arguments)
}
