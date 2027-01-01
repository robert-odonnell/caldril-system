[CmdletBinding()]
param(
    # How long the campaign fuzzes (default: 75).
    [int] $Minutes = 75,

    # 2: the two mutators side by side, each for the whole time; 1: one after
    # the other, each for half of it.
    [int] $Jobs = 2,

    # The generators' seed (default: today's date as YYYYMMDD, UTC).
    [int] $Seed = 0,

    # Instructions an interpreter mutant may run (default: 30000).
    [int] $Budget = 30000,

    # Where the dated report directories go (default: artifacts/fuzz-campaign).
    [string] $Reports,

    # Run the existing sanitizer build without building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The standing fuzz campaign under the sanitizers (engineering/threat-model.html,
# W3; engineering/vm-loader-hardening.html, "The nightly campaign"). The sanitizer
# build is GCC's, so the campaign runs on Linux, under PowerShell 7 or bash.
if (-not $IsLinux) { throw 'the fuzz campaign needs the linux-gcc-asan build (GCC on Linux)' }
if ($Jobs -ne 1 -and $Jobs -ne 2) { throw '-Jobs must be 1 or 2' }
if ($Minutes -le 0) { throw '-Minutes must be positive' }
$root = Get-RillRoot
if ($Seed -eq 0) { $Seed = [int]([DateTime]::UtcNow.ToString('yyyyMMdd')) }
if (-not $Reports) { $Reports = Join-Path $root 'artifacts/fuzz-campaign' }

# One directory a run: the date, and a number after it for a second run that day.
$day = [DateTime]::UtcNow.ToString('yyyy-MM-dd')
$directory = Join-Path $Reports $day
for ($run = 2; Test-Path $directory; ++$run) { $directory = Join-Path $Reports "$day-$run" }
New-Item -ItemType Directory -Force -Path $directory | Out-Null
$directory = (Resolve-Path $directory).Path

if (-not $NoBuild) {
    Write-Host "> $(Join-Path $PSScriptRoot 'build.ps1') -Preset linux-gcc-asan -Config release -Target rill_vm_loader_fuzz"
    & (Join-Path $PSScriptRoot 'build.ps1') -Preset linux-gcc-asan -Config release -Target rill_vm_loader_fuzz
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
$fuzzer = Join-Path $root 'components/caldril-vm/out/build/linux-gcc-asan/Release/rill_vm_loader_fuzz'
if (-not (Test-Path $fuzzer)) { throw "'$fuzzer' was not found; run without -NoBuild" }

# The sanitizers' options, as the preset's CTest runs set them (components/caldril-vm/CMakePresets.json):
# nothing recovers, so the first report ends the child it happened in.
if (-not $env:ASAN_OPTIONS) { $env:ASAN_OPTIONS = 'detect_leaks=1:strict_string_checks=1:detect_stack_use_after_return=1:check_initialization_order=1' }
if (-not $env:UBSAN_OPTIONS) { $env:UBSAN_OPTIONS = 'print_stacktrace=1:halt_on_error=1' }

$seconds = $Minutes * 60
if ($Jobs -ne 2) { $seconds = [int]($seconds / 2) }
$common = @('--seeds', (Join-Path $root 'components/caldril-vm/tests/fuzz/seeds'), '--seeds', (Join-Path $root 'components/caldril-vm/tests/fuzz/seeds/programs'),
            '--seed', "$Seed", '--time-limit', "$seconds", '--campaign-dir', $directory)
$runs = [ordered]@{
    loader = @('--mutator', 'loader') + $common
    interp = @('--mutator', 'interp', '--budget', "$Budget") + $common
}

# Each mutator in a process of its own, its output in <mutator>.log (and
# <mutator>.err.log: Start-Process keeps the two streams apart).
function Start-Mutator([string] $name) {
    $arguments = $runs[$name] | ForEach-Object { '"' + $_ + '"' }
    Write-Host "> $fuzzer $($arguments -join ' ') > $(Join-Path $directory "$name.log")"
    Start-Process -FilePath $fuzzer -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $directory "$name.log") -RedirectStandardError (Join-Path $directory "$name.err.log")
}
$status = @{}
if ($Jobs -eq 2) {
    $processes = @{ loader = (Start-Mutator 'loader'); interp = (Start-Mutator 'interp') }
    foreach ($name in $runs.Keys) { $processes[$name].WaitForExit(); $status[$name] = $processes[$name].ExitCode }
} else {
    foreach ($name in $runs.Keys) { $process = Start-Mutator $name; $process.WaitForExit(); $status[$name] = $process.ExitCode }
}

# Each supervisor ends with one line, "fuzz-campaign: mutator=... findings=N", and
# a FINDING line for each finding.
$lines = @{}
$findings = 0
$findingLines = @()
foreach ($name in $runs.Keys) {
    $log = Get-Content (Join-Path $directory "$name.log") -ErrorAction SilentlyContinue
    $line = @($log | Where-Object { $_ -match '^fuzz-campaign: mutator=' } | Select-Object -Last 1)
    $lines[$name] = if ($line.Count -gt 0) { $line[0] -replace '^fuzz-campaign: mutator=', '' } else { '' }
    if ($lines[$name] -match ' findings=(\d+)') { $findings += [int]$Matches[1] }
    $findingLines += @($log | Where-Object { $_ -match '^  FINDING' })
}
$exit = if ($findings -gt 0) { 1 } else { 0 }
$state = "findings=$findings"
if (-not $lines['loader'] -or -not $lines['interp'] -or $status['loader'] -eq 2 -or $status['interp'] -eq 2) {
    $exit = 2
    $state += " ERROR (loader exit $($status['loader']), interp exit $($status['interp']))"
}
$loaderText = if ($lines['loader']) { $lines['loader'] } else { 'loader: no summary' }
$interpText = if ($lines['interp']) { $lines['interp'] } else { 'interp: no summary' }
$summary = "fuzz-campaign $day seed=$Seed minutes=$Minutes jobs=${Jobs}: $loaderText | $interpText | $state | $directory"
Set-Content -Path (Join-Path $directory 'findings.txt') -Value $findingLines
Set-Content -Path (Join-Path $directory 'summary.txt') -Value $summary
Add-Content -Path (Join-Path $Reports 'summary.log') -Value $summary
$findingLines | ForEach-Object { Write-Host $_ }
Write-Host $summary
exit $exit
