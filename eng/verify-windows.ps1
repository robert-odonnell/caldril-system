[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$root = Split-Path -Parent $PSScriptRoot
Write-Host "> dotnet run scripts/intrinsics/generate.cs -- --root $root --check"
& dotnet run (Join-Path $root "scripts/intrinsics/generate.cs") -- --root $root --check
if ($LASTEXITCODE) { throw "the intrinsic table's copies differ from caldril-contracts/intrinsics.json" }

foreach ($script in 'build-windows.ps1', 'test-windows.ps1', 'test-examples.ps1') {
    $scriptPath = Join-Path $PSScriptRoot $script
    Write-Host "> $scriptPath"
    & $scriptPath
}

Write-Host "Windows build, test, packaging, and example gate passed."
