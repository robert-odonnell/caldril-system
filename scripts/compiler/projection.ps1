[CmdletBinding()]
param(
    # Print this module's projection.
    [string] $Module,

    # The old module, or a directory of modules or of guard observations.
    [string] $Before,

    # The new module or directory, named the same way.
    [string] $After,

    # Also write the comparison as JSON to this file.
    [string] $Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# The index-free contract projection of RMOD modules (C2 step H4; components/caldril-compiler/src/csharp/tools/Caldril.ModuleGuard).
Assert-Command 'dotnet' 'Install the .NET SDK.'
$arguments = @('run', '--project', 'src/csharp/tools/Caldril.ModuleGuard', '--')
if ($Module) {
    if ($Before -or $After -or $Json) { throw '-Module takes no other option.' }
    $arguments += @('project', (Resolve-Path -LiteralPath $Module).Path)
}
else {
    if (-not $Before -or -not $After) { throw 'Give -Module, or -Before and -After.' }
    $arguments += @('compare', (Resolve-Path -LiteralPath $Before).Path, (Resolve-Path -LiteralPath $After).Path)
    if ($Json) { $arguments += @('--json', [System.IO.Path]::GetFullPath($Json)) }
}
Invoke-Logged -FilePath 'dotnet' -Arguments $arguments -WorkingDirectory (Join-Path (Get-RillRoot) 'components/caldril-compiler')
