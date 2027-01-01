[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release',

    # Package this already-built bundle (for example bin/wasm) instead of building one.
    [string] $Bundle,

    # The package directory; it is replaced (default: artifacts/packages/caldril-compiler-wasm).
    [string] $Out,

    # Also write the package as an npm tarball beside the directory (npm pack).
    [switch] $Tarball
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# caldril-browser without the VM into artifacts/bundles/compiler-wasm, then the package
# (eng/publish-compiler-wasm.mjs), including std/TypeScript.declarations and its .br.
# Both compilation routes are smoke-tested before publication.
Assert-Command -Name 'node' -Hint 'Install Node 24.'
if (-not $Bundle) {
    $Bundle = Join-Path (Get-RillRoot) 'artifacts' 'bundles' 'compiler-wasm'
    $configuration = ConvertTo-CMakeConfiguration $Config
    if ($IsWindows) {
        Invoke-EngScript -Name 'build-wasm.ps1' -Parameters @{ Configuration = $configuration; SkipRuntime = $true; OutputDirectory = $Bundle }
    }
    else {
        Invoke-EngShell -Name 'build-wasm.sh' -Arguments @('--configuration', $configuration, '--skip-runtime', '--output-directory', $Bundle)
    }
}
$arguments = @((Join-Path (Get-RillRoot) 'eng' 'publish-compiler-wasm.mjs'), '--bundle', $Bundle)
if ($Out) { $arguments += @('--out', $Out) }
if ($Tarball) { $arguments += '--tarball' }
Invoke-Logged -FilePath 'node' -Arguments $arguments
