[CmdletBinding()]
param(
    # The .rmod to run.
    [Parameter(Mandatory)]
    [string] $Module,

    # caldril-run runs the program; caldril-trace also traces every call on stderr.
    [ValidateSet('caldril-run', 'caldril-trace')]
    [string] $Tool = 'caldril-run',

    # Exported entry to run (default: main).
    [string] $Entry,

    # Directory holding referenced modules (default: bin/std).
    [string] $ModulePath,

    # Grants: all, or <service>[:<right>[,<right>...]] (services console, fs, clock, args, spawn).
    [string[]] $Allow,

    # Leave the console in its raw mode.
    [switch] $RawConsole,

    [ValidateRange(1, [int]::MaxValue)]
    [int] $MaxIsolates,

    [ValidateRange(1, [int]::MaxValue)]
    [int] $MaxFibers,

    [ValidateRange(1, [int]::MaxValue)]
    [int] $MaxQueue,

    # The root heap budget in logical bytes; each child's default quota is an eighth.
    [ValidateRange(1, [int]::MaxValue)]
    [int] $MaxHeap,

    # Arguments for the program, passed after --.
    [string[]] $ProgramArgs
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$bin = Join-Path (Get-RillRoot) 'bin'
$toolPath = Join-Path $bin (Get-ExecutableName $Tool)
if (-not (Test-Path -LiteralPath $toolPath -PathType Leaf)) {
    throw "'$toolPath' was not found. Build the packaged toolchain first (scripts/package/build.ps1)."
}
if (-not $ModulePath) { $ModulePath = Join-Path $bin 'std' }

$arguments = @($Module, '--module-path', $ModulePath)
if ($Entry) { $arguments += @('--entry', $Entry) }
foreach ($grant in @($Allow | Where-Object { $_ })) { $arguments += @('--allow', $grant) }
if ($RawConsole) { $arguments += '--raw-console' }
if ($MaxIsolates) { $arguments += @('--max-isolates', "$MaxIsolates") }
if ($MaxFibers) { $arguments += @('--max-fibers', "$MaxFibers") }
if ($MaxQueue) { $arguments += @('--max-queue', "$MaxQueue") }
if ($MaxHeap) { $arguments += @('--max-heap', "$MaxHeap") }
if ($ProgramArgs) { $arguments += @('--') + $ProgramArgs }
Invoke-Logged -FilePath $toolPath -Arguments $arguments
