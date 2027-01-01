[CmdletBinding()]
param(
    [ValidateSet("Debug", "Release")]
    [string] $Configuration = "Release",

    # The directory the browser app bundle is written to. It is replaced.
    [string] $OutputDirectory,

    # Build only the compiler, leaving the runtime out of the bundle. The page
    # then compiles but cannot run what it compiles.
    [switch] $SkipRuntime,

    # Also build the runtime's portable tests with Emscripten and run them
    # under Node: the f64 math and number formatting against the recorded f64 results.
    [switch] $Test
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Reproducible across checkout paths (each component's eng/ReproducibleBuild.props); not run on Windows yet.
$env:ContinuousIntegrationBuild = "true"
$global:LASTEXITCODE = 0

# Elsewhere the workload's packs are laid out for that platform; build-wasm.sh
# knows them, so `npm run build` works on Linux too.
if (-not $IsWindows) {
    $shellArguments = @((Join-Path $PSScriptRoot "build-wasm.sh"), "--configuration", $Configuration)
    if ($OutputDirectory) { $shellArguments += @("--output-directory", $OutputDirectory) }
    if ($SkipRuntime) { $shellArguments += "--skip-runtime" }
    if ($Test) { $shellArguments += "--test" }
    Write-Host "> bash $($shellArguments -join ' ')"
    & bash @shellArguments
    exit $LASTEXITCODE
}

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

# The newest pack of one Emscripten component, as the wasm-tools workload
# installed it. Every component of one Emscripten release ships as its own
# pack, and they must be used as a set.
function Get-EmscriptenPack {
    param(
        [Parameter(Mandatory)]
        [string] $PacksRoot,

        [Parameter(Mandatory)]
        [string] $Component,

        [Parameter(Mandatory)]
        [string] $EmscriptenVersion
    )

    $packRoot = Join-Path $PacksRoot `
        "Microsoft.NET.Runtime.Emscripten.$EmscriptenVersion.$Component.win-x64"
    if (-not (Test-Path -LiteralPath $packRoot -PathType Container)) {
        throw "The Emscripten '$Component' pack for $EmscriptenVersion was not found at '$packRoot'. Run 'dotnet workload install wasm-tools'."
    }

    $version = Get-ChildItem -LiteralPath $packRoot -Directory |
        Sort-Object -Property { [version] $_.Name } -Descending |
        Select-Object -First 1
    if ($null -eq $version) {
        throw "The Emscripten '$Component' pack at '$packRoot' has no versions."
    }

    return (Join-Path $version.FullName "tools")
}

Assert-CommandAvailable "dotnet.exe" "Install the .NET 10 SDK pinned by components/caldril-compiler/global.json."

if ($Test) {
    if ($SkipRuntime) {
        throw "-Test runs the runtime's tests, so it cannot be combined with -SkipRuntime."
    }
    # Taken before the Emscripten packs put their own Node first on PATH: the
    # tests need a Node with WebAssembly exception handling, as the pages do.
    Assert-CommandAvailable "node.exe" "Install Node 24 to run the WebAssembly tests."
    $testNode = (Get-Command "node.exe").Source
}

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$compilerRoot = Join-Path $repositoryRoot "components/caldril-compiler"
$vmRoot = Join-Path $repositoryRoot "components/caldril-vm"
$compilerProject = Join-Path $compilerRoot "src\csharp\tools\caldril-compile\caldril-compile.csproj"
$browserToolProject = Join-Path $compilerRoot "src\csharp\tools\caldril-browser\caldril-browser.csproj"

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $repositoryRoot "bin\wasm"
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$repositoryPrefix = $repositoryRoot.TrimEnd(
    [IO.Path]::DirectorySeparatorChar,
    [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
if (-not $OutputDirectory.StartsWith(
        $repositoryPrefix,
        [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to replace the output directory '$OutputDirectory' outside the repository."
}

# One workload supplies both halves of this bundle: the .NET WebAssembly
# runtime the compiler needs, and the Emscripten toolchain the VM needs.
$workloads = & dotnet.exe workload list
if ($LASTEXITCODE -ne 0) {
    throw "dotnet workload list failed with exit code $LASTEXITCODE."
}
if ($null -eq ($workloads | Select-String -Pattern "^\s*wasm-tools\s")) {
    throw "The 'wasm-tools' workload is not installed. Run 'dotnet workload install wasm-tools'."
}

Write-Host "Building the $Configuration browser bundle"

if (Test-Path -LiteralPath $OutputDirectory) {
    Remove-Item -LiteralPath $OutputDirectory -Recurse -Force
}

Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
    "publish",
    $browserToolProject,
    "--configuration",
    $Configuration,
    "-p:WasmAppDir=$OutputDirectory")

# The compiler resolves its runtime library by path, so the page fetches it and
# writes it into the virtual file system before compiling.
# It is built here rather than taken from `bin`, so this script does not
# depend on a prior Windows build.
$toolchainOutput = Join-Path $OutputDirectory "std"
New-Item -ItemType Directory -Path $toolchainOutput | Out-Null

Push-Location $OutputDirectory
try {
    Invoke-NativeCommand -FilePath "dotnet.exe" -Arguments @(
        "run", "--project", $compilerProject, "--configuration", $Configuration, "--",
        "compile", (Join-Path $repositoryRoot "components/caldril-compiler/src/csharp/Caldril.TypeScript.Runtime/Library/Caldril.TypeScript.Runtime.rproj"),
        "--output", (Join-Path $toolchainOutput "Caldril.TypeScript.Runtime.rhil"))
}
finally {
    Pop-Location
}

# The TypeScript page runs the repository's own example, so the bundle carries
# its source. The page compiles the source rather than shipping a module built
# here, which is what makes it a demonstration of both halves of the bundle.
$exampleOutput = Join-Path $OutputDirectory "examples"
New-Item -ItemType Directory -Path $exampleOutput | Out-Null
Copy-Item `
    -LiteralPath (Join-Path $repositoryRoot "examples\familytree.ts") `
    -Destination $exampleOutput `
    -Force

$bundleFiles = [Collections.Generic.List[string]]::new()
$bundleFiles.AddRange([string[]] @(
    "index.html",
    "main.js",
    "typescript.html",
    "typescript.js",
    "caldril-compiler.js",
    "caldril-wire.js",
    "examples\familytree.ts",
    "_framework\dotnet.js",
    "_framework\caldril-browser.wasm",
    "std\Caldril.TypeScript.Runtime.rhil",
    "std\TypeScript.declarations"))

if (-not $SkipRuntime) {
    # The VM is C++, so it goes through Emscripten rather than the .NET
    # WebAssembly SDK. The toolchain is the one the wasm-tools workload
    # installed, which is why this needs no separate emsdk.
    $dotnetRoot = Split-Path -Parent (Get-Command "dotnet.exe").Source
    $packsRoot = Join-Path $dotnetRoot "packs"
    if (-not (Test-Path -LiteralPath $packsRoot -PathType Container)) {
        throw "The .NET packs directory was not found at '$packsRoot'."
    }

    $emscriptenVersions = Get-ChildItem -LiteralPath $packsRoot -Directory `
            -Filter "Microsoft.NET.Runtime.Emscripten.*.Sdk.win-x64" |
        ForEach-Object {
            if ($_.Name -match "^Microsoft\.NET\.Runtime\.Emscripten\.(?<version>[0-9.]+)\.Sdk\.win-x64$") {
                [pscustomobject] @{ Version = [version] $Matches.version; Text = $Matches.version }
            }
        } |
        Sort-Object -Property Version -Descending
    if ($null -eq $emscriptenVersions -or @($emscriptenVersions).Count -eq 0) {
        throw "No Emscripten SDK pack was found under '$packsRoot'. Run 'dotnet workload install wasm-tools'."
    }
    $emscriptenVersion = @($emscriptenVersions)[0].Text

    $emscriptenSdk = Get-EmscriptenPack $packsRoot "Sdk" $emscriptenVersion
    $emscriptenPython = Get-EmscriptenPack $packsRoot "Python" $emscriptenVersion
    $emscriptenNode = Get-EmscriptenPack $packsRoot "Node" $emscriptenVersion
    $emscriptenCache = Get-EmscriptenPack $packsRoot "Cache" $emscriptenVersion

    $toolchainFile = Join-Path $emscriptenSdk "emscripten\cmake\Modules\Platform\Emscripten.cmake"
    if (-not (Test-Path -LiteralPath $toolchainFile -PathType Leaf)) {
        throw "The Emscripten CMake toolchain was not found at '$toolchainFile'."
    }

    # Environment variables are the process's, not the script's, so everything
    # set from here on outlives this script and belongs to whoever ran it. The
    # Emscripten packs put their own Node and Python at the front of PATH, and
    # that Node has no npm beside it, so a shell that built the bundle would be
    # left unable to run one. What this sets, it puts back.
    $environmentBefore = @{}
    foreach ($name in @(
            "Path", "EMSDK_PYTHON", "PYTHONPATH", "PYTHONHOME",
            "DOTNET_EMSCRIPTEN_LLVM_ROOT", "DOTNET_EMSCRIPTEN_BINARYEN_ROOT",
            "DOTNET_EMSCRIPTEN_NODE_JS", "EM_CONFIG", "EM_CACHE",
            "EM_FROZEN_CACHE")) {
        $environmentBefore[$name] = [Environment]::GetEnvironmentVariable($name)
    }

    try {

    # emcc reads its tool locations from the config file in the SDK pack, which
    # reads them back out of these variables.
    $env:EMSDK_PYTHON = Join-Path $emscriptenPython "python.exe"
    $env:PYTHONPATH = $emscriptenPython
    $env:PYTHONHOME = ""
    $env:DOTNET_EMSCRIPTEN_LLVM_ROOT = Join-Path $emscriptenSdk "bin"
    $env:DOTNET_EMSCRIPTEN_BINARYEN_ROOT = $emscriptenSdk
    $env:DOTNET_EMSCRIPTEN_NODE_JS = Join-Path $emscriptenNode "bin\node.exe"
    $env:EM_CONFIG = Join-Path $emscriptenSdk "emscripten\.emscripten"
    $env:EM_CACHE = Join-Path $emscriptenCache "emscripten\cache"
    $env:EM_FROZEN_CACHE = "1"
    $env:Path = (@(
        (Join-Path $emscriptenSdk "emscripten"),
        $emscriptenPython,
        (Join-Path $emscriptenSdk "bin"),
        (Join-Path $emscriptenNode "bin"),
        $env:Path) -join [IO.Path]::PathSeparator)

    # Visual Studio supplies CMake and Ninja; this build needs neither MSVC nor
    # the developer environment, only those two tools.
    if ($null -eq (Get-Command "cmake.exe" -ErrorAction SilentlyContinue) -or
        $null -eq (Get-Command "ninja.exe" -ErrorAction SilentlyContinue)) {
        $programFilesX86 = [Environment]::GetFolderPath(
            [Environment+SpecialFolder]::ProgramFilesX86)
        $vsWherePath = Join-Path $programFilesX86 "Microsoft Visual Studio\Installer\vswhere.exe"
        if (Test-Path -LiteralPath $vsWherePath -PathType Leaf) {
            $installationPath = & $vsWherePath -latest -products "*" -property installationPath |
                Select-Object -First 1
            if (-not [string]::IsNullOrWhiteSpace($installationPath)) {
                $cmakeRoot = Join-Path $installationPath.Trim() `
                    "Common7\IDE\CommonExtensions\Microsoft\CMake"
                Add-ExecutableDirectory (Join-Path $cmakeRoot "CMake\bin\cmake.exe")
                Add-ExecutableDirectory (Join-Path $cmakeRoot "Ninja\ninja.exe")
            }
        }
    }
    Assert-CommandAvailable "cmake.exe" "Install CMake 3.25 or later, or the Visual Studio CMake tools."
    Assert-CommandAvailable "ninja.exe" "Install Ninja, or the Visual Studio CMake tools."

    $vmBuildDirectory = Join-Path $vmRoot "out\build\emscripten"
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @(
        "-S", $vmRoot,
        "-B", $vmBuildDirectory,
        "-G", "Ninja",
        "-DCMAKE_TOOLCHAIN_FILE=$toolchainFile",
        "-DCMAKE_BUILD_TYPE=$Configuration",
        "-DBUILD_TESTING=OFF")
    # The second target is a module that links the same host with a C++
    # service of its own, which the browser tests drive
    # (components/caldril-vm/tests/browser/native-service-wasm.test.mjs); it is not bundled.
    Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @(
        "--build", $vmBuildDirectory, "--target", "rill_vm_browser", "rill_vm_native_service_test")

    if ($Test) {
        # The platform-independence tests, built by the same
        # toolchain as the runtime and run under Node, where the native build
        # runs them under CTest.
        Invoke-NativeCommand -FilePath "cmake.exe" -Arguments @(
            "--build", $vmBuildDirectory, "--target", "rill_vm_portable_tests")
        Invoke-NativeCommand -FilePath $testNode -Arguments @(
            (Join-Path $vmBuildDirectory "portable-tests\rill_vm_portable_tests.js"))
    }

    foreach ($artifact in @("caldril-vm.js", "caldril-vm.wasm")) {
        $built = Join-Path $vmBuildDirectory $artifact
        if (-not (Test-Path -LiteralPath $built -PathType Leaf)) {
            throw "The VM build completed without producing '$built'."
        }
        Copy-Item -LiteralPath $built -Destination $OutputDirectory -Force
    }
    foreach ($script in @("caldril-runtime.js", "caldril-worker.js", "caldril-service-bridge.js", "caldril-files.js")) {
        Copy-Item `
            -LiteralPath (Join-Path $vmRoot "src\tools\browser\$script") `
            -Destination $OutputDirectory `
            -Force
    }

    $bundleFiles.AddRange([string[]] @(
        "caldril-vm.js", "caldril-vm.wasm", "caldril-runtime.js", "caldril-worker.js", "caldril-service-bridge.js", "caldril-files.js"))

    }
    finally {
        foreach ($name in $environmentBefore.Keys) {
            [Environment]::SetEnvironmentVariable($name, $environmentBefore[$name])
        }
    }
}

foreach ($requiredFile in $bundleFiles) {
    $artifact = Join-Path $OutputDirectory $requiredFile
    if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) {
        throw "The browser bundle is missing '$requiredFile'."
    }
}

Write-Host "Browser bundle written to $OutputDirectory"
Write-Host "Serve it over HTTP, not from disk: npm run dev"
