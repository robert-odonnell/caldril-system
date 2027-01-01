[CmdletBinding()]
param(
    # What to delete (default: all).
    [ValidateSet('vm', 'wasm', 'dotnet', 'bin', 'scratch', 'all')]
    [string[]] $Scope = @('all')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Deletes build output only; every path here is ignored by git.
$root = Get-RillRoot
$all = $Scope -contains 'all'
$targets = [Collections.Generic.List[string]]::new()
if ($all -or $Scope -contains 'vm') { $targets.Add((Join-Path $root 'components/caldril-vm/out')) }
if ($all -or $Scope -contains 'wasm') {
    $targets.Add((Join-Path $root 'components/caldril-vm/out/build/emscripten'))
    $targets.Add((Join-Path $root 'bin/wasm'))
}
if ($all -or $Scope -contains 'bin') { $targets.Add((Join-Path $root 'bin')) }
if ($all -or $Scope -contains 'scratch') {
    $targets.Add((Join-Path $root '.scratch'))
    $targets.Add((Join-Path $root '.tmp'))
}
if ($all -or $Scope -contains 'dotnet') {
    foreach ($tree in @('compiler', 'components/caldril-rdpg', 'components/caldril-shapes', 'components/caldril-contracts', 'components/caldril-vm/hosting')) {
        Get-ChildItem -LiteralPath (Join-Path $root $tree) -Directory -Recurse -Force |
            Where-Object { $_.Name -in @('bin', 'obj') -and (Test-Path -LiteralPath (Join-Path $_.Parent.FullName '*.csproj')) } |
            ForEach-Object { $targets.Add($_.FullName) }
    }
}

foreach ($target in $targets) {
    if (Test-Path -LiteralPath $target) {
        Write-Host "> Remove-Item -Recurse -Force $target"
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
Write-Host 'Clean.'
