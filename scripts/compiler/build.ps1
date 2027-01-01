[CmdletBinding()]
param(
    [ValidateSet('debug', 'release')]
    [string] $Config = 'debug',

    [string] $Project
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$compiler = Join-Path (Get-RillRoot) 'components/caldril-compiler'
$configuration = ConvertTo-CMakeConfiguration $Config
if ($Project) {
    $found = @(Get-ChildItem -Path $compiler -Recurse -Filter "$Project.csproj" |
        Where-Object { $_.FullName -notmatch '[\\/](bin|obj)[\\/]' })
    if ($found.Count -eq 0) { throw "no project named '$Project' under compiler/ (a name is a .csproj file name without the extension)" }
    if ($found.Count -gt 1) { throw "'$Project' names $($found.Count) projects under compiler/: $($found.FullName -join ', ')" }
    Invoke-Logged -FilePath 'dotnet' -Arguments @('build', $found[0].FullName, '--configuration', $configuration) -WorkingDirectory $compiler
    return
}
Invoke-Logged -FilePath 'dotnet' -Arguments @('restore', 'Caldril.Compiler.slnx') -WorkingDirectory $compiler
Invoke-Logged -FilePath 'dotnet' -Arguments @('build', 'Caldril.Compiler.slnx', '--configuration', $configuration, '--no-restore') -WorkingDirectory $compiler
