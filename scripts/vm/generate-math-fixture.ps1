[CmdletBinding()]
param(
    # Directory containing rill_generate_math_fixture (default: native Debug).
    [string] $Build,
    # Where to write the fixture (default: components/caldril-vm/tests/portable/fixtures/f64-math.bin).
    [string] $Output
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$vm = Join-Path (Get-RillRoot) 'components/caldril-vm'
if (!$Build) { $Build = Join-Path $vm "out/build/$(Get-DefaultVmPreset)/Debug" }
if (!$Output) { $Output = Join-Path $vm 'tests/portable/fixtures/f64-math.bin' }
$generator = Join-Path $Build (Get-ExecutableName 'rill_generate_math_fixture')
if (!(Test-Path -LiteralPath $generator -PathType Leaf)) {
    throw "Missing $generator. Run rl run vm.build --target rill_generate_math_fixture."
}
Invoke-Logged -FilePath $generator -Arguments @($Output)
