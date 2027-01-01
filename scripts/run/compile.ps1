[CmdletBinding()]
param(
    # A .ts source, or a .rproj project.
    [Parameter(Mandatory)]
    [string] $Source,

    # Output .rmod (default: beside the input).
    [string] $Output,

    # Prebuilt RMOD references.
    [string[]] $Reference,

    # Frontend (default: from the source file's extension).
    [ValidateSet('ts', 'typescript')]
    [string] $Lang,

    # Per-stage diagnostic error limit.
    [ValidateRange(1, [int]::MaxValue)]
    [int] $ErrorLimit,

    # The root a TypeScript entry file's relative imports stay in.
    [string] $SourceRoot,

    # TypeScript level.
    [ValidateSet('2', '3', '4')]
    [string] $Level = '4'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# bin/caldril-compile when the toolchain is packaged (scripts/package/build), otherwise
# the compiler from source through dotnet run.
$compiler = Join-Path (Get-RillRoot) 'bin' (Get-ExecutableName 'caldril-compile')
$arguments = @('compile', $Source, '--level', $Level)
if ($Output) { $arguments += @('--output', $Output) }
foreach ($path in @($Reference | Where-Object { $_ })) { $arguments += @('--reference', $path) }
if ($Lang) { $arguments += @('--lang', $Lang) }
if ($ErrorLimit) { $arguments += @('--error-limit', "$ErrorLimit") }
if ($SourceRoot) { $arguments += @('--source-root', $SourceRoot) }

if (Test-Path -LiteralPath $compiler -PathType Leaf) {
    Invoke-Logged -FilePath $compiler -Arguments $arguments
}
else {
    $project = Join-Path (Get-RillRoot) 'components/caldril-compiler/src/csharp/tools/caldril-compile/caldril-compile.csproj'
    Invoke-Logged -FilePath 'dotnet' -Arguments (@('run', '--project', $project, '--') + $arguments)
}
