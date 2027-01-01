[CmdletBinding()]
param(
    # Run every test suite when recording known conformance failures. Build and
    # setup failures still stop immediately, and the final result still fails.
    [switch] $ContinueOnTestFailure
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$global:LASTEXITCODE = 0
$testFailures = [System.Collections.Generic.List[string]]::new()

function Invoke-NativeCommand {
    param(
        [Parameter(Mandatory)]
        [string] $FilePath,

        [Parameter(Mandatory)]
        [string[]] $Arguments
    )

    Write-Host "> $FilePath $($Arguments -join ' ')"
    & $FilePath @Arguments
    if ($LASTEXITCODE -ne 0) {
        if ($ContinueOnTestFailure -and
            ($FilePath -eq "ctest.exe" -or
                ($FilePath -eq "dotnet.exe" -and $Arguments[0] -eq "test"))) {
            $testFailures.Add("$FilePath $($Arguments -join ' ') (exit $LASTEXITCODE)")
            Write-Warning "Test suite failed; continuing to record the remaining suites."
            return
        }
        throw "Command '$FilePath' failed with exit code $LASTEXITCODE."
    }
}

function Add-ExecutableDirectory {
    param(
        [Parameter(Mandatory)]
        [string] $ExecutablePath
    )

    if (Test-Path -LiteralPath $ExecutablePath -PathType Leaf) {
        $directory = Split-Path -Parent $ExecutablePath
        $env:Path = "$directory$([IO.Path]::PathSeparator)$env:Path"
    }
}

function Assert-CommandAvailable {
    param(
        [Parameter(Mandatory)]
        [string] $CommandName,

        [Parameter(Mandatory)]
        [string] $InstallHint
    )

    if ($null -eq (Get-Command $CommandName -ErrorAction SilentlyContinue)) {
        throw "Required command '$CommandName' was not found. $InstallHint"
    }
}

if (-not [Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows)) {
    throw "This gate requires Windows and the Visual C++ toolchain."
}

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$vmRoot = Join-Path $repositoryRoot "components/caldril-vm"
$compilerRoot = Join-Path $repositoryRoot "components/caldril-compiler"
$rdpgRoot = Join-Path $repositoryRoot "components/caldril-rdpg"
$shapesRoot = Join-Path $repositoryRoot "components/caldril-shapes"

$programFilesX86 = [Environment]::GetFolderPath(
    [Environment+SpecialFolder]::ProgramFilesX86)
$vsWherePath = Join-Path $programFilesX86 "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path -LiteralPath $vsWherePath -PathType Leaf)) {
    $vsWhereCommand = Get-Command "vswhere.exe" -ErrorAction SilentlyContinue
    if ($null -eq $vsWhereCommand) {
        throw "vswhere.exe was not found. Install Visual Studio or Build Tools with the Desktop development with C++ workload."
    }
    $vsWherePath = $vsWhereCommand.Source
}

$installationPath = & $vsWherePath `
    -latest `
    -products "*" `
    -requires "Microsoft.VisualStudio.Component.VC.Tools.x86.x64" `
    -property installationPath |
    Select-Object -First 1
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($installationPath)) {
    throw "No Visual Studio installation with the x64 Visual C++ tools was found."
}
$installationPath = $installationPath.Trim()

$vsDevCmdPath = Join-Path $installationPath "Common7\Tools\VsDevCmd.bat"
if (-not (Test-Path -LiteralPath $vsDevCmdPath -PathType Leaf)) {
    throw "The Visual Studio developer environment was not found at '$vsDevCmdPath'."
}

$developerCommand = "call `"$vsDevCmdPath`" -no_logo -arch=x64 -host_arch=x64 >nul && set"
$environmentLines = & cmd.exe /d /s /c $developerCommand
if ($LASTEXITCODE -ne 0) {
    throw "VsDevCmd.bat failed with exit code $LASTEXITCODE."
}
$developerPath = $null
foreach ($line in $environmentLines) {
    $separator = $line.IndexOf("=")
    if ($separator -le 0) {
        continue
    }

    $name = $line.Substring(0, $separator)
    $value = $line.Substring($separator + 1)
    if ($name.Equals("PATH", [StringComparison]::OrdinalIgnoreCase)) {
        if ($value.IndexOf("\VC\Tools\MSVC\", [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            $developerPath = $value
        }
        continue
    }

    [Environment]::SetEnvironmentVariable(
        $name,
        $value,
        [EnvironmentVariableTarget]::Process)
}
if ([string]::IsNullOrWhiteSpace($developerPath)) {
    throw "VsDevCmd.bat did not provide an MSVC tool path."
}
$env:Path = $developerPath

# Visual Studio ships CMake and Ninja with the C++ tooling, but not every
# VsDevCmd configuration adds those directories to PATH.
$visualStudioCMakeRoot = Join-Path $installationPath "Common7\IDE\CommonExtensions\Microsoft\CMake"
if ($null -eq (Get-Command "cmake.exe" -ErrorAction SilentlyContinue)) {
    Add-ExecutableDirectory (Join-Path $visualStudioCMakeRoot "CMake\bin\cmake.exe")
}
if ($null -eq (Get-Command "ninja.exe" -ErrorAction SilentlyContinue)) {
    Add-ExecutableDirectory (Join-Path $visualStudioCMakeRoot "Ninja\ninja.exe")
}

Assert-CommandAvailable "cl.exe" "Install the x64 Visual C++ tools."
Assert-CommandAvailable "cmake.exe" "Install CMake 3.25 or later, or the Visual Studio CMake tools."
Assert-CommandAvailable "ctest.exe" "Install CMake 3.25 or later, or the Visual Studio CMake tools."
Assert-CommandAvailable "ninja.exe" "Install Ninja, or the Visual Studio CMake tools."
Assert-CommandAvailable "dotnet.exe" "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."

Write-Host "Using Visual C++ from $installationPath"

$configureArguments = @("--preset", "windows-msvc")
$cmakeCachePath = Join-Path $vmRoot "out\build\windows-msvc\CMakeCache.txt"
if (Test-Path -LiteralPath $cmakeCachePath -PathType Leaf) {
    $generatorEntry = Select-String `
        -LiteralPath $cmakeCachePath `
        -Pattern "^CMAKE_GENERATOR:INTERNAL=" |
        Select-Object -First 1
    if ($null -eq $generatorEntry -or
        $generatorEntry.Line -ne "CMAKE_GENERATOR:INTERNAL=Ninja Multi-Config") {
        $configureArguments += "--fresh"
    }
}

Push-Location $vmRoot
try {
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments $configureArguments
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @("--build", "--preset", "windows-msvc-debug")
    # The tools that the compiler's tests run (components/caldril-compiler/tests/VmTools.cs).
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @("--build", "--preset", "windows-msvc-release", "--target",
        "caldril-run", "caldril-trace", "caldril-debug", "caldril-disassemble", "caldril_host", "rill_host_conformance", "rill_package_native_probe")
    Invoke-NativeCommand -FilePath "ctest.exe" -Arguments @("--preset", "windows-msvc-debug")
}
finally {
    Pop-Location
}

$runnerPath = Join-Path $vmRoot "out\build\windows-msvc\Release\caldril-run.exe"
if (-not (Test-Path -LiteralPath $runnerPath -PathType Leaf)) {
    throw "The VM build completed without producing '$runnerPath'."
}
# The whole gate: the everyday tier and the weekly one, whatever passed before.
$env:RILL_TEST_TIER = 'all'
$env:RILL_TEST_FORCE = '1'
Write-Host 'Test tier: everyday and weekly.'

Push-Location $rdpgRoot
try {
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "test",
        "Rdpg.sln",
        "--configuration",
        "Debug",
        "--nologo")
}
finally {
    Pop-Location
}

Push-Location $shapesRoot
try {
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "run",
        "--project",
        "Caldril.Shapes.Tests",
        "--configuration",
        "Release")
}
finally {
    Pop-Location
}

# Visual Studio builds a project through its own MSBuild, which must find the
# source generator and the pipeline assemblies beside it from an analyzer
# project reference.
$visualStudioMSBuildPath = Join-Path $installationPath "MSBuild\Current\Bin\MSBuild.exe"
if (-not (Test-Path -LiteralPath $visualStudioMSBuildPath -PathType Leaf)) {
    throw "Visual Studio's MSBuild was not found at '$visualStudioMSBuildPath'."
}
Invoke-NativeCommand -FilePath $visualStudioMSBuildPath -Arguments @(
    (Join-Path $rdpgRoot "examples\tiny-language\TinyLanguage.csproj"),
    "-restore",
    "-nologo",
    "-verbosity:minimal",
    "-p:Configuration=Debug")

Push-Location $compilerRoot
try {
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @("restore", "Caldril.Compiler.slnx")
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "build",
        "Caldril.Compiler.slnx",
        "--configuration",
        "Debug",
        "--no-restore")
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "test",
        "Caldril.Compiler.slnx",
        "--configuration",
        "Debug",
        "--no-build",
        "--no-restore",
        "-m:1")
}
finally {
    Pop-Location
}

# The .NET hosting library and its worked example. The example
# drives the built compiler and caldril_host.dll out of bin/, so it skips rather
# than fails when the tree has not been built.
$hostingRoot = Join-Path $repositoryRoot "components/caldril-vm/hosting/dotnet"
Push-Location $hostingRoot
try {
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @("restore", "Caldril.Hosting.slnx")
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "build",
        "Caldril.Hosting.slnx",
        "--configuration",
        "Debug",
        "--no-restore")
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "test",
        "Caldril.Hosting.slnx",
        "--configuration",
        "Debug",
        "--no-build",
        "--no-restore")
}
finally {
    Pop-Location
}

if ($testFailures.Count -gt 0) {
    throw ("Windows test gate failed:`n - " + ($testFailures -join "`n - "))
}

Write-Host "Windows Visual C++ and .NET 10 gate passed."
