[CmdletBinding()]
param(
    # The packaged toolchain to test (default: bin).
    [string] $BinPath,

    # Per-process time limit for each compile and run.
    [ValidateRange(1, 300)]
    [int] $TimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$parameters = @{ TimeoutSeconds = $TimeoutSeconds }
if ($BinPath) { $parameters.BinPath = $BinPath }
Invoke-EngScript -Name 'test-examples.ps1' -Parameters $parameters
