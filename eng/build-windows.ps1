[CmdletBinding()]
param(
    [ValidateSet("Debug", "Release")]
    [string] $Configuration = "Release"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Reproducible across checkout paths (each component's eng/ReproducibleBuild.props); not run on Windows yet.
$env:ContinuousIntegrationBuild = "true"
$global:LASTEXITCODE = 0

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

function Get-DeduplicatedPath {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string] $Path
    )

    $separator = [IO.Path]::PathSeparator
    $seen = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase)
    $kept = [Collections.Generic.List[string]]::new()

    foreach ($entry in $Path.Split($separator)) {
        if ([string]::IsNullOrWhiteSpace($entry)) {
            continue
        }

        $key = $entry.Trim().Trim([char]34).TrimEnd(
            [IO.Path]::DirectorySeparatorChar,
            [IO.Path]::AltDirectorySeparatorChar)
        if ($seen.Add($key)) {
            $kept.Add($entry)
        }
    }

    return [string]::Join($separator, $kept)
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

function Copy-DirectoryContents {
    param(
        [Parameter(Mandatory)]
        [string] $Source,

        [Parameter(Mandatory)]
        [string] $Destination
    )

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        throw "Build output directory '$Source' was not produced."
    }

    $items = @(Get-ChildItem -LiteralPath $Source -Force)
    if ($items.Count -eq 0) {
        throw "Build output directory '$Source' is empty."
    }

    foreach ($item in $items) {
        Copy-Item `
            -LiteralPath $item.FullName `
            -Destination $Destination `
            -Recurse `
            -Force
    }
}

if (-not [Runtime.InteropServices.RuntimeInformation]::IsOSPlatform(
        [Runtime.InteropServices.OSPlatform]::Windows)) {
    throw "This build requires Windows and the Visual C++ toolchain."
}

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$vmRoot = Join-Path $repositoryRoot "components/caldril-vm"
$compilerRoot = Join-Path $repositoryRoot "components/caldril-compiler"
$binRoot = [IO.Path]::GetFullPath((Join-Path $repositoryRoot "bin"))
$stagingRoot = [IO.Path]::GetFullPath((
    Join-Path $repositoryRoot ".scratch\build-windows\$Configuration"))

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
# VsDevCmd.bat prepends its tool directories to the PATH it inherits. Running
# this script twice in one shell would otherwise stack a second copy of that
# prefix, and a few runs later cmd.exe rejects the next invocation with "The
# input line is too long."
$env:Path = Get-DeduplicatedPath $developerPath

# Visual Studio supplies CMake and Ninja, but not every developer environment
# adds them to PATH.
$visualStudioCMakeRoot = Join-Path $installationPath "Common7\IDE\CommonExtensions\Microsoft\CMake"
if ($null -eq (Get-Command "cmake.exe" -ErrorAction SilentlyContinue)) {
    Add-ExecutableDirectory (Join-Path $visualStudioCMakeRoot "CMake\bin\cmake.exe")
}
if ($null -eq (Get-Command "ninja.exe" -ErrorAction SilentlyContinue)) {
    Add-ExecutableDirectory (Join-Path $visualStudioCMakeRoot "Ninja\ninja.exe")
}

Assert-CommandAvailable "cl.exe" "Install the x64 Visual C++ tools."
Assert-CommandAvailable "cmake.exe" "Install CMake 3.25 or later, or the Visual Studio CMake tools."
Assert-CommandAvailable "ninja.exe" "Install Ninja, or the Visual Studio CMake tools."
Assert-CommandAvailable "dotnet.exe" "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."

Write-Host "Using Visual C++ from $installationPath"
Write-Host "Building $Configuration artifacts"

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

$commands = Get-Content -LiteralPath (Join-Path $repositoryRoot 'scripts/toolchain/commands.json') -Raw | ConvertFrom-Json
$nativeFiles = @($commands.native | ForEach-Object { "$_.exe" })
$managedFiles = @($commands.managed | ForEach-Object { "$_.exe" })
$vmBuildPreset = "windows-msvc-$($Configuration.ToLowerInvariant())"
Push-Location $vmRoot
try {
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments $configureArguments
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments (
        @("--build", "--preset", $vmBuildPreset, "--target") + $commands.native)
}
finally {
    Pop-Location
}

$runtimeIdentifier = "win-x64"
$repositoryPrefix = $repositoryRoot.TrimEnd(
    [IO.Path]::DirectorySeparatorChar,
    [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if (-not $stagingRoot.StartsWith(
        $repositoryPrefix,
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to replace unexpected staging directory '$stagingRoot'."
}
if (Test-Path -LiteralPath $stagingRoot) {
    Remove-Item -LiteralPath $stagingRoot -Recurse -Force
}
$compilerOutput = Join-Path $stagingRoot "caldril-compile"
New-Item -ItemType Directory -Path $stagingRoot | Out-Null

Push-Location $compilerRoot
try {
    # Restore must resolve the same ReadyToRun tools that publish will use.
    $readyToRun = @()
    if ($Configuration -eq "Release") {
        $readyToRun = @("-p:PublishReadyToRun=true")
    }
    foreach ($tool in $commands.managed) {
        $project = "src/csharp/tools/$tool/$tool.csproj"
        Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments (@(
            "restore",
            $project,
            "--runtime",
            $runtimeIdentifier) + $readyToRun)
        Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments (@(
            "publish",
            $project,
            "--configuration",
            $Configuration,
            "--runtime",
            $runtimeIdentifier,
            "--self-contained",
            "true",
            "--output",
            (Join-Path $stagingRoot $tool),
            "-p:PublishSingleFile=true",
            "-p:IncludeNativeLibrariesForSelfExtract=true",
            "--no-restore") + $readyToRun)
    }
}
finally {
    Pop-Location
}

$standardLibraryOutput = Join-Path $compilerOutput "std"
New-Item -ItemType Directory -Path $standardLibraryOutput | Out-Null

$compilerExecutable = Join-Path $compilerOutput "caldril-compile.exe"
Push-Location $compilerOutput
try {
    # The TypeScript runtime library, built by this caldril-compile, beside it
    # (engineering/typescript-evolution/phase-3/34-runtime-library-in-typescript.html).
    Invoke-NativeCommand -FilePath $compilerExecutable -Arguments @(
        "compile",
        (Join-Path $repositoryRoot "components/caldril-compiler\src\csharp\Caldril.TypeScript.Runtime\Library\Caldril.TypeScript.Runtime.rproj"),
        "--output",
        (Join-Path $standardLibraryOutput "Caldril.TypeScript.Runtime.rhil"))
}
finally {
    Pop-Location
}

$expectedBinRoot = [IO.Path]::GetFullPath((Join-Path $repositoryRoot "bin"))
if (-not $binRoot.Equals($expectedBinRoot, [StringComparison]::OrdinalIgnoreCase) -or
    -not ([IO.Path]::GetDirectoryName($binRoot)).Equals(
        $repositoryRoot,
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to replace unexpected artifact directory '$binRoot'."
}

if (Test-Path -LiteralPath $binRoot) {
    Remove-Item -LiteralPath $binRoot -Recurse -Force
}
New-Item -ItemType Directory -Path $binRoot | Out-Null

foreach ($tool in $commands.managed) {
    Copy-DirectoryContents -Source (Join-Path $stagingRoot $tool) -Destination $binRoot
}

$nativeOutput = Join-Path $vmRoot "out\build\windows-msvc\$Configuration"
foreach ($artifactName in $nativeFiles + "caldril_host.dll") {
    $artifactPath = Join-Path $nativeOutput $artifactName
    if (-not (Test-Path -LiteralPath $artifactPath -PathType Leaf)) {
        throw "VM build completed without producing '$artifactPath'."
    }
    Copy-Item -LiteralPath $artifactPath -Destination $binRoot -Force

    $symbols = Join-Path $nativeOutput "$([IO.Path]::GetFileNameWithoutExtension($artifactName)).pdb"
    if (Test-Path -LiteralPath $symbols -PathType Leaf) {
        Copy-Item -LiteralPath $symbols -Destination $binRoot -Force
    }
}

foreach ($requiredFile in $managedFiles + $nativeFiles + @(
    "caldril_host.dll",
    "typescript/lib.es5.d.ts", "typescript/caldril/lib.profile.d.ts", "typescript/caldril/Caldril.TypeScript.Runtime/console.ts")) {
    $artifact = Join-Path $binRoot $requiredFile
    if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
        throw "Artifact staging did not produce '$artifact'."
    }
}

$runtimeLibrary = Join-Path $binRoot "std\Caldril.TypeScript.Runtime.rhil"
if (-not (Test-Path -LiteralPath $runtimeLibrary -PathType Leaf)) {
    throw "Artifact staging did not produce '$runtimeLibrary'."
}

# The host SDK: headers, caldril_host and the standard services for 64-bit Visual C++, with the CMake package.
$sdkRoot = Join-Path $binRoot "sdk"
Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @(
    "--install", (Join-Path $vmRoot "out\build\windows-msvc"), "--config", $Configuration,
    "--component", "CaldrilHostSDK", "--prefix", $sdkRoot)
foreach ($requiredFile in @(
    "bin/caldril_host.dll", "lib/caldril_host.lib", "lib/rill_stdhost.lib",
    "include/caldril/caldril_host.h", "include/caldril/caldril_native.h", "include/caldril/caldril_stdhost.h", "include/caldril/services.h",
    "lib/cmake/CaldrilHost/CaldrilHostConfig.cmake", "lib/cmake/CaldrilHost/CaldrilHostConfigVersion.cmake")) {
    if (-not (Test-Path -LiteralPath (Join-Path $sdkRoot $requiredFile) -PathType Leaf)) {
        throw "The host SDK is missing '$requiredFile'."
    }
}

$nugetOutput = Join-Path $binRoot "sdk/nuget"
# The package's files carry the VM commit's time (PackCompiler.proj says why). Its version names
# the caldril-vm commit, so it is packed only from a clean caldril-vm tree (CONTRACT-HOST-010(5)).
if (-not (git -C $vmRoot status --porcelain)) {
    $vmTime = [DateTimeOffset]::FromUnixTimeSeconds([long](git -C $vmRoot log -1 --format=%ct HEAD)).UtcDateTime.ToString("yyyy-MM-ddTHH:mm:ssZ")
    Push-Location (Join-Path $vmRoot "hosting/dotnet")
    try {
        Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
            "pack", "Caldril.Hosting/Caldril.Hosting.csproj", "--configuration", $Configuration,
            "--output", $nugetOutput, "-p:RillNativeDirectory=$binRoot", "-p:DeterministicTimestamp=$vmTime")
    }
    finally {
        Pop-Location
    }
}
else {
    Write-Warning "Caldril.Hosting package not built: caldril-vm has uncommitted changes"
}

# Compiler packages name the commits they are built from, so they are packed only from clean
# caldril-compiler, caldril-shapes and caldril-rdpg trees; compiler.pack refuses a modified one outright.
$shapesRoot = Join-Path (Split-Path $compilerRoot -Parent) "caldril-shapes"
$rdpgRoot = Join-Path (Split-Path $compilerRoot -Parent) "caldril-rdpg"
if (-not (git -C $compilerRoot status --porcelain) -and
    -not (git -C $shapesRoot status --porcelain) -and
    -not (git -C $rdpgRoot status --porcelain)) {
    Push-Location $compilerRoot
    try {
        Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
            "msbuild", "eng/PackCompiler.proj")
    }
    finally {
        Pop-Location
    }
}
else {
    Write-Warning "compiler packages not built: caldril-compiler, caldril-shapes or caldril-rdpg has uncommitted changes"
}

# The same record as eng/write-sdk-manifest.py writes on Linux, without the Emscripten version.
$hostHeader = Get-Content -LiteralPath (Join-Path $sdkRoot "include/caldril/caldril_host.h") -Raw
$abiVersion = @("MAJOR", "MINOR" | ForEach-Object {
    if ($hostHeader -notmatch "(?m)^#define RILL_ABI_VERSION_$_\s+(\d+)u") { throw "Missing Host ABI $_ version in caldril_host.h." }
    $Matches[1]
}) -join "."
$sourceState = {
    param([string] $Directory)
    [ordered]@{
        commit = [string](git -C $Directory rev-parse HEAD)
        dirty = [bool](git -C $Directory status --porcelain --ignore-submodules=none)
    }
}
$sdkFiles = [string[]](@(Get-ChildItem -LiteralPath $sdkRoot -Recurse -File |
    ForEach-Object { [IO.Path]::GetRelativePath($sdkRoot, $_.FullName).Replace("\", "/") }) + "caldril-sdk.json")
[Array]::Sort($sdkFiles, [StringComparer]::Ordinal)
$manifest = [ordered]@{
    "caldril-system" = & $sourceState $repositoryRoot
    "caldril-vm" = & $sourceState $vmRoot
    hostAbiVersion = $abiVersion
    files = $sdkFiles
} | ConvertTo-Json -Depth 4
[IO.File]::WriteAllText((Join-Path $sdkRoot "caldril-sdk.json"), $manifest.Replace("`r`n", "`n") + "`n")

Write-Host "The Emscripten host SDK is built by package.build on Linux only. This build includes the Visual C++ host SDK and the NuGet packages."
Write-Host "Build artifacts copied to $binRoot"
Remove-Item -LiteralPath $stagingRoot -Recurse -Force
