[CmdletBinding()]
param(
    # CMake configure preset (components/caldril-vm/CMakePresets.json). Default: the host's.
    [ValidateSet('windows-msvc', 'linux-gcc', 'linux-gcc-asan')]
    [string] $Preset,

    [ValidateSet('debug', 'release', 'relwithdebinfo')]
    [string] $Config = 'debug',

    # Build only these targets (caldril-disassemble, caldril-run, caldril-trace, caldril-debug, caldril_host, ...).
    [string[]] $Target,

    # Build only the tools that the compiler's tests run.
    [switch] $Tools,

    # Reconfigure from scratch and rebuild everything.
    [switch] $Clean
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

if (-not $Preset) { $Preset = Get-DefaultVmPreset }
if ($Preset -eq 'windows-msvc') {
    if (-not $IsWindows) { throw 'The windows-msvc preset needs Windows and Visual C++.' }
    Enter-VisualStudioEnvironment | Out-Null
}
elseif ($IsWindows) {
    throw "The $Preset preset needs Linux; use windows-msvc here."
}

$vm = Join-Path (Get-RillRoot) 'components/caldril-vm'
$configure = @('--preset', $Preset)
if ($Clean) { $configure += '--fresh' }
Invoke-Logged -FilePath 'cmake' -Arguments $configure -WorkingDirectory $vm

$build = @('--build', '--preset', "$Preset-$($Config.ToLowerInvariant())")
if ($Config -eq 'relwithdebinfo') {
    $build = @('--build', (Join-Path $vm 'out/build' $Preset), '--config', 'RelWithDebInfo')
}
if ($Tools) { $Target = @($Target | Where-Object { $_ }) + @('caldril-run', 'caldril-trace', 'caldril-debug', 'caldril-disassemble', 'caldril_host', 'rill_host_conformance', 'rill_package_native_probe') }
if ($Target) { $build += @('--target') + $Target }
if ($Clean) { $build += '--clean-first' }
Invoke-Logged -FilePath 'cmake' -Arguments $build -WorkingDirectory $vm
