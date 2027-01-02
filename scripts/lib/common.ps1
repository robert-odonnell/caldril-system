# Shared helpers for scripts/<group>/<verb>.ps1 (roberts-launcher's REGISTRY.md).
# Dot-source it after the script's param block:  . (Join-Path $PSScriptRoot '../lib/common.ps1')

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$global:LASTEXITCODE = 0

$script:RillRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..' '..'))

function Get-RillRoot { $script:RillRoot }

# Prints a command, then runs it; a non-zero exit ends the script with that code.
function Invoke-Logged {
    param(
        [Parameter(Mandatory)] [string] $FilePath,
        [string[]] $Arguments = @(),
        [string] $WorkingDirectory
    )

    $quoted = @($Arguments | ForEach-Object { if ($_ -match '\s') { "'$_'" } else { $_ } })
    if ($WorkingDirectory) {
        Write-Host "> (cd $WorkingDirectory) $FilePath $($quoted -join ' ')"
        Push-Location $WorkingDirectory
    }
    else {
        Write-Host "> $FilePath $($quoted -join ' ')"
    }
    try {
        $global:LASTEXITCODE = 0
        & $FilePath @Arguments
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
    }
    finally {
        if ($WorkingDirectory) { Pop-Location }
    }
}

# Runs one of the repository's eng/*.ps1 scripts, which throw on failure.
function Invoke-EngScript {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [hashtable] $Parameters = @{}
    )

    $path = Join-Path (Get-RillRoot) 'eng' $Name
    $shown = foreach ($key in $Parameters.Keys) {
        $value = $Parameters[$key]
        if ($value -is [switch] -or $value -is [bool]) { if ($value) { "-$key" } }
        else { "-$key $value" }
    }
    Write-Host "> $path $($shown -join ' ')"
    & $path @Parameters
}

# Runs one of the repository's eng/*.sh scripts (Linux).
function Invoke-EngShell {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [string[]] $Arguments = @()
    )

    Invoke-Logged -FilePath 'bash' -Arguments (@((Join-Path (Get-RillRoot) 'eng' $Name)) + $Arguments)
}

function Assert-Command {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $Hint
    )

    if ($null -eq (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required command '$Name' was not found. $Hint"
    }
}

# How many processors a run may use: as many as asked for, half of them when 0.
function Get-CoreCount {
    param([int] $Asked)

    $all = [Environment]::ProcessorCount
    if ($Asked -eq 0) { return [int][Math]::Ceiling($all / 2) }
    if ($Asked -lt 1 -or $Asked -gt $all) { throw "-Cores is a number from 1 to $all, not $Asked." }
    $Asked
}

# CMake's spelling of a registry configuration.
function ConvertTo-CMakeConfiguration {
    param([Parameter(Mandatory)] [string] $Config)

    switch ($Config.ToLowerInvariant()) {
        'debug' { 'Debug' }
        'release' { 'Release' }
        'relwithdebinfo' { 'RelWithDebInfo' }
        default { throw "Unknown configuration '$Config'." }
    }
}

function Get-DefaultVmPreset {
    if ($IsWindows) { 'windows-msvc' } else { 'linux-gcc' }
}

function Get-ExecutableName {
    param([Parameter(Mandatory)] [string] $Name)
    if ($IsWindows) { "$Name.exe" } else { $Name }
}

# Imports the x64 Visual C++ developer environment into this process, as
# eng/test-windows.ps1 does, and puts Visual Studio's CMake and Ninja on PATH
# when nothing else supplies them. Returns the Visual Studio installation path.
function Enter-VisualStudioEnvironment {
    if (-not $IsWindows) { throw 'The Visual C++ environment exists only on Windows.' }
    if (Get-Command 'cl.exe' -ErrorAction SilentlyContinue) {
        if ($env:VSINSTALLDIR) { return $env:VSINSTALLDIR.TrimEnd('\') }
    }

    $programFilesX86 = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    $vsWhere = Join-Path $programFilesX86 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vsWhere -PathType Leaf)) {
        $command = Get-Command 'vswhere.exe' -ErrorAction SilentlyContinue
        if ($null -eq $command) {
            throw 'vswhere.exe was not found. Install Visual Studio or Build Tools with the Desktop development with C++ workload.'
        }
        $vsWhere = $command.Source
    }

    $installation = & $vsWhere -latest -products '*' `
        -requires 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' `
        -property installationPath | Select-Object -First 1
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($installation)) {
        throw 'No Visual Studio installation with the x64 Visual C++ tools was found.'
    }
    $installation = $installation.Trim()

    $vsDevCmd = Join-Path $installation 'Common7\Tools\VsDevCmd.bat'
    Write-Host "> cmd /c `"$vsDevCmd`" -arch=x64 -host_arch=x64 && set"
    $lines = & cmd.exe /d /s /c "call `"$vsDevCmd`" -no_logo -arch=x64 -host_arch=x64 >nul && set"
    if ($LASTEXITCODE -ne 0) { throw "VsDevCmd.bat failed with exit code $LASTEXITCODE." }
    foreach ($line in $lines) {
        $separator = $line.IndexOf('=')
        if ($separator -le 0) { continue }
        [Environment]::SetEnvironmentVariable($line.Substring(0, $separator), $line.Substring($separator + 1))
    }

    $cmakeRoot = Join-Path $installation 'Common7\IDE\CommonExtensions\Microsoft\CMake'
    foreach ($tool in @(@('cmake.exe', 'CMake\bin'), @('ninja.exe', 'Ninja'))) {
        if ($null -eq (Get-Command $tool[0] -ErrorAction SilentlyContinue)) {
            $directory = Join-Path $cmakeRoot $tool[1]
            if (Test-Path -LiteralPath (Join-Path $directory $tool[0])) {
                $env:Path = "$directory;$env:Path"
            }
        }
    }
    Assert-Command 'cl.exe' 'Install the x64 Visual C++ tools.'
    return $installation
}
