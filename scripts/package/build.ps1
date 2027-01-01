[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'release'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Replaces bin/ with caldril-compile, caldril-index, caldril-disassemble, caldril-run, caldril-trace, caldril-debug, the caldril_host
# shared library and bin/std: eng/build-windows.ps1 on Windows (Visual C++),
# eng/build-linux.sh on Linux (GCC 15).
$configuration = ConvertTo-CMakeConfiguration $Config
if ($IsWindows) {
    Invoke-EngScript -Name 'build-windows.ps1' -Parameters @{ Configuration = $configuration }
}
else {
    Invoke-EngShell -Name 'build-linux.sh' -Arguments @('--configuration', $configuration)
}
