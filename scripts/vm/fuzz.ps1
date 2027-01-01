[CmdletBinding()]
param(
    # CMake configure preset (components/caldril-vm/CMakePresets.json). Default: the host's;
    # linux-gcc-asan is the sanitizer build.
    [ValidateSet('windows-msvc', 'linux-gcc', 'linux-gcc-asan')]
    [string] $Preset,

    # Debug keeps the runtime's assertions.
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    # The generator's seed.
    [int] $Seed = 1,

    # Mutants to run.
    [int] $Iterations = 100000,

    # The first iteration.
    [int] $First = 0,

    # First, for every seed of at most this many bytes: each byte set to each
    # of a few values, and the module cut at every length.
    [int] $Sweep = 1500,

    # Instructions a verified mutant may run (default: the fuzzer's, 20000).
    [int] $Budget = 0,

    # Directories of seed modules; their references are found in a directory's
    # lib subdirectory, in <seed>.refs beside a seed, or in -Lib.
    [string[]] $Seeds,

    # Directories of libraries, named after their module (Std.rmod).
    [string[]] $Lib,

    # Leave out seeds larger than this, their libraries included.
    [int] $MaxSeedBytes = 0,

    # Leave out seeds this VM refuses instead of failing.
    [switch] $AllowStaleSeeds,

    # Where a failing mutant is written (default: artifacts/vm-fuzz).
    [string] $Output,

    # Run this iteration alone, verbosely.
    [int] $Replay = -1,

    # Judge one module from a file, such as a failure's mutant.
    [string] $Run,

    # Print a line every this many cases.
    [int] $Progress = 0,

    # loader (default): bytes of any section; interp: code only, guided by the
    # seed's frame tables and its own run, so that most mutants verify and execute.
    [ValidateSet('loader', 'interp')]
    [string] $Mutator,

    # With -Replay: leave out these mutations or patches (i,j,...), as a
    # campaign's replay command does.
    [string] $Drop,

    # Start no iteration after this many seconds.
    [int] $TimeLimit = 0,

    # Run the existing build without building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Run the module loader's mutation fuzzer (engineering/vm-loader-hardening.html).
$root = Get-RillRoot
if (-not $Preset) { $Preset = Get-DefaultVmPreset }
if (-not $NoBuild) {
    Write-Host "> $(Join-Path $PSScriptRoot 'build.ps1') -Preset $Preset -Config $Config -Target rill_vm_loader_fuzz"
    & (Join-Path $PSScriptRoot 'build.ps1') -Preset $Preset -Config $Config -Target rill_vm_loader_fuzz
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}

if (-not $Output) { $Output = Join-Path $root 'artifacts/vm-fuzz' }
New-Item -ItemType Directory -Force -Path $Output | Out-Null
$binary = Join-Path $root 'components/caldril-vm/out/build' $Preset (ConvertTo-CMakeConfiguration $Config) (Get-ExecutableName 'rill_vm_loader_fuzz')
$arguments = @()
if (-not $Seeds) { $Seeds = @(Join-Path $root 'components/caldril-vm/tests/fuzz/seeds') }
foreach ($directory in $Seeds) { $arguments += @('--seeds', $directory) }
foreach ($directory in @($Lib | Where-Object { $_ })) { $arguments += @('--lib', $directory) }
$arguments += @('--seed', "$Seed", '--iterations', "$Iterations", '--sweep', "$Sweep", '--output', $Output)
if ($First -gt 0) { $arguments += @('--first', "$First") }
if ($Budget -gt 0) { $arguments += @('--budget', "$Budget") }
if ($MaxSeedBytes -gt 0) { $arguments += @('--max-seed-bytes', "$MaxSeedBytes") }
if ($AllowStaleSeeds) { $arguments += '--allow-stale-seeds' }
if ($Replay -ge 0) { $arguments += @('--replay', "$Replay") }
if ($Run) { $arguments += @('--run', $Run) }
if ($Progress -gt 0) { $arguments += @('--progress', "$Progress") }
if ($Mutator) { $arguments += @('--mutator', $Mutator) }
if ($Drop) { $arguments += @('--drop', $Drop) }
if ($TimeLimit -gt 0) { $arguments += @('--time-limit', "$TimeLimit") }

# The sanitizers' options, as the preset's CTest runs set them
# (components/caldril-vm/CMakePresets.json): leaks are findings, and the first report ends the run.
if ($Preset -eq 'linux-gcc-asan') {
    if (-not $env:ASAN_OPTIONS) { $env:ASAN_OPTIONS = 'detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1:check_initialization_order=1' }
    if (-not $env:UBSAN_OPTIONS) { $env:UBSAN_OPTIONS = 'print_stacktrace=1:halt_on_error=1' }
}
Invoke-Logged -FilePath $binary -Arguments $arguments
