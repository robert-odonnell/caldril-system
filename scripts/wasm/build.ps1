[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release',

    # The directory the browser bundle is written to; it is replaced (default: bin/wasm).
    [string] $OutputDirectory,

    # Build only the compiler, leaving the runtime out of the bundle.
    [switch] $SkipRuntime,

    # Also build the runtime's portable tests with Emscripten and run them under Node.
    [switch] $Test
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The compiler through the .NET WebAssembly SDK and the VM through the
# Emscripten toolchain of the same wasm-tools workload: eng/build-wasm.ps1 on
# Windows, eng/build-wasm.sh on Linux.
$configuration = ConvertTo-CMakeConfiguration $Config
if ($IsWindows) {
    $parameters = @{ Configuration = $configuration }
    if ($OutputDirectory) { $parameters.OutputDirectory = $OutputDirectory }
    if ($SkipRuntime) { $parameters.SkipRuntime = $true }
    if ($Test) { $parameters.Test = $true }
    Invoke-EngScript -Name 'build-wasm.ps1' -Parameters $parameters
}
else {
    $arguments = @('--configuration', $configuration)
    if ($OutputDirectory) { $arguments += @('--output-directory', $OutputDirectory) }
    if ($SkipRuntime) { $arguments += '--skip-runtime' }
    if ($Test) { $arguments += '--test' }
    Invoke-EngShell -Name 'build-wasm.sh' -Arguments $arguments
}
