[CmdletBinding()]
param(
    # CMake configure preset (components/caldril-vm/CMakePresets.json). Default: the host's.
    [ValidateSet('windows-msvc', 'linux-gcc', 'linux-gcc-asan')]
    [string] $Preset,

    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    # Run only tests whose name matches this regular expression (ctest -R).
    [string] $Filter,

    # Run the tests of the existing build without building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

if (-not $Preset) { $Preset = Get-DefaultVmPreset }
if (-not $NoBuild) {
    Write-Host "> $(Join-Path $PSScriptRoot 'build.ps1') -Preset $Preset -Config $Config"
    & (Join-Path $PSScriptRoot 'build.ps1') -Preset $Preset -Config $Config
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
if ($Preset -eq 'windows-msvc') { Enter-VisualStudioEnvironment | Out-Null }

$arguments = @('--preset', "$Preset-$($Config.ToLowerInvariant())")
if ($Filter) { $arguments += @('-R', $Filter) }
Invoke-Logged -FilePath 'ctest' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-vm')
