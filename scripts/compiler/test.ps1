[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    # Which test project: every one in the solution, or one of them.
    [ValidateSet('all', 'compiler', 'backend', 'rmod', 'guard', 'typescript', 'grammarcheck')]
    [string] $Project = 'all',

    # A dotnet test --filter expression, e.g. FullyQualifiedName~CompileToolApplicationTests.
    [string] $Filter,

    # The sweeps of the weekly tier are left out by default.
    [ValidateSet('everyday', 'weekly', 'all')]
    [string] $Tier = 'everyday',

    # Run the tests that already passed on the same inputs too.
    [switch] $Force,

    # Test the existing build without restoring or building.
    [switch] $NoBuild
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$compiler = Join-Path (Get-RillRoot) 'components/caldril-compiler'
$configuration = ConvertTo-CMakeConfiguration $Config
$target = switch ($Project) {
    'all' { 'Caldril.Compiler.slnx' }
    'compiler' { 'tests/Caldril.Compiler.Tests/Caldril.Compiler.Tests.csproj' }
    'backend' { 'tests/Caldril.Backend.Tests/Caldril.Backend.Tests.csproj' }
    'rmod' { 'tests/Caldril.Rmod.FragmentTests/Caldril.Rmod.FragmentTests.csproj' }
    'guard' { 'tests/Caldril.ModuleGuard.Tests/Caldril.ModuleGuard.Tests.csproj' }
    'typescript' { 'tests/Caldril.TypeScript.Frontend.Tests/Caldril.TypeScript.Frontend.Tests.csproj' }
    'grammarcheck' { 'tests/Caldril.TypeScriptGrammarCheck.Tests/Caldril.TypeScriptGrammarCheck.Tests.csproj' }
}

# The execution tests run the VM's Release tools (scripts/vm/build with -Config release -Tools).
$env:RILL_TEST_TIER = $Tier
if ($Force) { $env:RILL_TEST_FORCE = '1' }
# -m:1: one test project at a time, since each already uses half the processors.
$arguments = @('test', $target, '--configuration', $configuration, '-m:1')
if ($NoBuild) { $arguments += @('--no-build', '--no-restore') }
if ($Filter) { $arguments += @('--filter', $Filter) }
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory $compiler
