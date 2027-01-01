[CmdletBinding()]
param(
    # The compiler to use (default: bin/caldril-compile; its std directory supplies the runtime library).
    [string] $Compiler
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Recompile the loader fuzzer's checked-in seed modules
# (engineering/vm-loader-hardening.html).
$root = Get-RillRoot
if (-not $Compiler) { $Compiler = Join-Path $root 'bin' (Get-ExecutableName 'caldril-compile') }
if (-not (Test-Path -LiteralPath $Compiler -PathType Leaf)) {
    throw "The compiler '$Compiler' was not found; run scripts/package/build.ps1 (rl run package.build) first."
}
$std = Join-Path (Split-Path -Parent $Compiler) 'std'
$runtime = Join-Path $std 'Caldril.TypeScript.Runtime.rhil'
if (-not (Test-Path -LiteralPath $runtime -PathType Leaf)) { throw "'$runtime' was not found beside the compiler." }

$seeds = Join-Path $root 'components/caldril-vm/tests/fuzz/seeds'
$src = Join-Path $seeds 'src'
$lib = Join-Path $seeds 'lib'
New-Item -ItemType Directory -Force -Path $lib | Out-Null
# tiny, objects and library, and Std and Prelude in lib, were compiled from Caldril, which this caldril-compile does not
# read. They keep the opcodes and metadata that only Caldril's compiler emitted in the fuzzers' reach.
Invoke-Logged -FilePath $Compiler -Arguments @('compile', '--level', '4', (Join-Path $src 'shapes/Shapes.rproj'), '--output', (Join-Path $seeds 'Shapes.rmod'))
Invoke-Logged -FilePath $Compiler -Arguments @('compile', '--level', '4', (Join-Path $src 'tasks/Tasks.rproj'), '--output', (Join-Path $seeds 'Tasks.rmod'))

# Only the linked image belongs in the loader corpus.
$units = Join-Path ([System.IO.Path]::GetTempPath()) ("Units-" + [guid]::NewGuid().ToString('N') + ".rhil")
try {
    Invoke-Logged -FilePath $Compiler -Arguments @('compile', '--level', '4', (Join-Path $src 'units/Units.rproj'), '--output', $units)
    Invoke-Logged -FilePath $Compiler -Arguments @('compile', '--level', '4', (Join-Path $src 'app/App.rproj'), '-r', $units, '--output', (Join-Path $seeds 'App.rmod'))
} finally {
    if (Test-Path -LiteralPath $units) { Remove-Item -LiteralPath $units -Force }
}

# Build the interpreter-directed mutator's programs from TypeScript frontend test programs. Those named in
# lower case were compiled from Caldril examples and VM proofs (isolates, records), and are kept.
# The loader-fuzz CTest pass does not read this directory.
$programs = Join-Path $seeds 'programs'
New-Item -ItemType Directory -Force -Path $programs | Out-Null
foreach ($project in @('matrix/Matrix', 'state-machine/StateMachine', 'dynamic-programming/DynamicProgramming', 'big-decimal/BigDecimal')) {
    $name = Split-Path -Leaf $project
    Invoke-Logged -FilePath $Compiler -Arguments @('compile', '--level', '4', (Join-Path $root "components/caldril-compiler/tests/Caldril.TypeScript.Frontend.Tests/Programs/$project.rproj"),
                                                '--output', (Join-Path $programs "$name.rmod"))
}

Get-ChildItem -LiteralPath $seeds, $lib, $programs -Filter '*.rmod' -File | ForEach-Object { '{0,9} {1}' -f $_.Length, $_.FullName }
