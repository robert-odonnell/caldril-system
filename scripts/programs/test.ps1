[CmdletBinding()]
param(
    # Every program, not a selection from every form.
    [switch] $All,

    # How many programs to select.
    [int] $Count = 6000,

    # Comma-separated sets of programs; every set but joins-next by default.
    [string] $Sets,

    # Only the programs whose id begins with this, e.g. closures/undefTyped.
    [string] $Only,

    # Options of caldril-compile for the programs, in one text, e.g. '--level 4 --called-only'.
    [string] $CompilerOptions,

    # The level to compile at.
    [ValidateSet('2', '3', '4')]
    [string] $Level = '3',

    # The toolchain whose host and runtime library to use (default: bin).
    [string] $BinPath,

    # Where to write the programs and the answers (default: a temporary directory).
    [string] $Out,

    # The answers.jsonl of an earlier run: list what matched Node then and does not now.
    [string] $Against,

    # How many processors to use (default: half of them).
    [int] $Cores,

    # Use the existing build of the compiler.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Compares generated programs with Node (components/caldril-compiler/tests/node-programs).
Assert-Command 'node' 'Install Node 24.'
$tests = Join-Path (Get-RillRoot) 'components/caldril-compiler/tests'
$bin = if ($BinPath) { [IO.Path]::GetFullPath($BinPath, $PWD) } else { Join-Path (Get-RillRoot) 'bin' }
if (-not (Test-Path -LiteralPath (Join-Path $bin 'std/Caldril.TypeScript.Runtime.rhil'))) {
    throw "$bin has no toolchain. Build it with: rl run package.build"
}
$coreCount = Get-CoreCount $Cores
if (-not $NoBuild) {
    Invoke-Logged -FilePath 'dotnet' -Arguments @('build', (Join-Path $tests 'Caldril.Hil.Combine'), '--configuration', 'Release', '-nodeReuse:false', '--verbosity', 'quiet')
}

$arguments = @((Join-Path $tests 'node-programs/run.mjs'), '--bin', $bin, '--at-once', "$coreCount", '--count', "$Count", '--level', $Level)
if ($All) { $arguments += '--all' }
if ($Sets) { $arguments += @('--sets', $Sets) }
if ($Only) { $arguments += @('--only', $Only) }
if ($Out) { $arguments += @('--out', $Out) }
if ($CompilerOptions) { $arguments += "--compiler-options=$CompilerOptions" }
if ($Against) { $arguments += @('--against', $Against) }
Invoke-Logged -FilePath 'node' -Arguments $arguments
