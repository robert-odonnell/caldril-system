[CmdletBinding()]
param(
    [ValidateSet('native', 'pack', 'test')]
    [string] $Mode = 'native',
    [ValidatePattern('^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$')]
    [string] $Version = '0.1.0-preview.3'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

$root = Get-RillRoot
$embed = Join-Path $root 'components/caldril-embedding'
if (!(Test-Path -LiteralPath "$embed/Caldril/Caldril.csproj")) {
    throw 'Initialize the embedding SDK with git submodule update --init components/caldril-embedding.'
}
$out = Join-Path $embed 'out'
$feed = Join-Path $out 'feed'
$optional = @('Caldril.Durable', 'Caldril.Durable.Memory', 'Caldril.Durable.Files', 'Caldril.Durable.Sql')
$compiler = Join-Path $root 'components/caldril-compiler'
$project = Join-Path $compiler 'src/csharp/tools/Caldril.Compiler.Native'
$serviceGen = Join-Path $root 'components/caldril-contracts/tools/Caldril.ServiceGen'
$rid = [Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
if ($rid -notin 'win-x64', 'linux-x64') { throw "Caldril embedding requires Windows x64 or Linux x64 with glibc. Found $rid." }
$stage = Join-Path $out "assets/$rid"
$publish = Join-Path $out "compiler/$rid"
$cmake = Join-Path $out "cmake/$rid"
$nativeFlags = @()
if ($Mode -ne 'pack') {
    if ($IsWindows) {
        $null = Enter-VisualStudioEnvironment
    }
    else {
        $env:CC = 'gcc-15'
        $env:CXX = 'g++-15'
        $nativeFlags = @('-p:CppCompilerAndLinker=gcc-15')
    }
}

# Keep Windows and Linux in agreement on the API, compiler resources and standard
# library. The parsed declaration cache is private to each compiler build.
function Get-InterfaceStamp {
    $inputs = @(
        "$project/caldril_compiler.h", "$embed/native/include/caldril.h", "$embed/native/include/caldril.hpp",
        "$root/components/caldril-vm/include/caldril/caldril_host.h", "$embed/native/src/embed.cpp",
        "$project/Compiler.cs", "$project/Exports.cs", "$serviceGen/Embedding/GuestModule.cs",
        "$root/components/caldril-vm/src/host_abi/caldril_host.cpp",
        "$root/components/caldril-vm/src/runtime/vm/machine_image.cpp",
        "$root/components/caldril-vm/src/runtime/vm/image_heap.cpp",
        "$root/components/caldril-vm/src/runtime/vm/image_fibers.cpp",
        "$root/components/caldril-vm/src/runtime/vm/image_stream.h"
    )
    $text = foreach ($file in $inputs) { [IO.File]::ReadAllText($file).ReplaceLineEndings([string][char]10) }
    $bytes = [Text.Encoding]::UTF8.GetBytes($text -join [char]0)
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
}

function Copy-RuntimeNotices {
    $assets = Get-Content -LiteralPath "$project/obj/project.assets.json" -Raw | ConvertFrom-Json -AsHashtable
    $id = "microsoft.netcore.app.runtime.nativeaot.$rid"
    $runtime = $assets.project.frameworks.'net10.0'.downloadDependencies | Where-Object { $_.name -eq $id }
    $release = $runtime.version.TrimStart('[').Split(',')[0]
    foreach ($folder in $assets.packageFolders.Keys) {
        $path = Join-Path $folder "$id/$release"
        if (Test-Path -LiteralPath "$path/LICENSE.TXT") {
            Copy-Item -LiteralPath "$path/LICENSE.TXT", "$path/THIRD-PARTY-NOTICES.TXT" -Destination "$stage/notices"
            return
        }
    }
    throw "Cannot find .NET Native AOT notices for $id $release."
}

function Build-NativeAssets {
    # Run from the compiler checkout to select the SDK pinned in global.json.
    Invoke-Logged dotnet @('build', "$embed/Caldril/Caldril.csproj", '-c', 'Release') $compiler
    Invoke-Logged dotnet (@('publish', "$project/Caldril.Compiler.Native.csproj", '-r', $rid, '-c', 'Release',
        '-m:1', '-o', $publish) + $nativeFlags) $compiler
    Invoke-Logged cmake @('-S', "$embed/native", '-B', $cmake, '-G', 'Ninja Multi-Config')
    Invoke-Logged cmake @('--build', $cmake, '--config', 'Release', '--target', 'caldril_embed', '--parallel', '3')
    Invoke-Logged cmake @('--install', $cmake, '--prefix', $stage, '--config', 'Release', '--component', 'CaldrilEmbedding')
    if ($IsWindows) {
        Copy-Item -LiteralPath "$publish/caldril_compiler.dll" -Destination "$stage/native"
        Copy-Item -LiteralPath "$project/bin/Release/net10.0/$rid/native/caldril_compiler.lib" -Destination "$stage/lib"
    } else {
        Copy-Item -LiteralPath "$publish/caldril_compiler.so" -Destination "$stage/native/libcaldril_compiler.so"
    }
    $null = New-Item -ItemType Directory -Path "$stage/notices" -Force
    Copy-RuntimeNotices
    $inputs = "$project/obj/Release/net10.0/$rid/inputs"
    [ordered]@{
        interface = Get-InterfaceStamp
        declarations = (Get-FileHash -LiteralPath "$inputs/typescript.pack").Hash
        standardLibrary = (Get-FileHash -LiteralPath "$inputs/Caldril.TypeScript.Runtime.rhil").Hash
    } | ConvertTo-Json | Set-Content -LiteralPath "$stage/inputs.json" -Encoding utf8NoBOM
    Write-Host "Native assets ready in $stage"
}

function New-EmbeddingPackage {
    $inputs = foreach ($platform in 'win-x64', 'linux-x64') {
        $stamp = "$out/assets/$platform/inputs.json"
        if (!(Test-Path -LiteralPath $stamp)) { throw "Stage the $platform output of embedding.build --mode native under $out/assets/$platform." }
        Get-Content -LiteralPath $stamp -Raw | ConvertFrom-Json
    }
    if ($inputs[0].interface -ne (Get-InterfaceStamp) -or $inputs[0].interface -ne $inputs[1].interface -or
        $inputs[0].declarations -ne $inputs[1].declarations) {
        throw 'The native builds disagree. Rebuild both from the same checkout.'
    }
    if ($inputs[0].standardLibrary -ne $inputs[1].standardLibrary) {
        throw 'The standard libraries differ. Rebuild both platforms from the same revision with matching line endings in Caldril.TypeScript.Runtime/Library.'
    }
    Invoke-Logged dotnet @('publish', "$serviceGen/Caldril.ServiceGen.csproj", '-c', 'Release', '--no-self-contained',
        '-p:UseAppHost=false', '-o', "$out/tool") $compiler
    Invoke-Logged dotnet @("$out/tool/caldril-servicegen.dll", '--contracts', "$embed/examples/contracts",
        '--embedding', "$out/generated") $compiler
    foreach ($sample in 'dotnet/Example.csproj', 'durable/Approval.csproj') {
        $example = Get-Content -LiteralPath "$embed/examples/$sample" -Raw
        $fileName = Split-Path -Leaf $sample
        $example.Replace('0.1.0-preview.3', $Version) | Set-Content -LiteralPath "$out/generated/$fileName" -NoNewline
    }
    foreach ($id in (@('Caldril') + $optional)) {
        Invoke-Logged dotnet @('pack', "$embed/$id/$id.csproj", '-c', 'Release', "-p:Version=$Version",
            "-p:PackageVersion=$Version", '-o', $feed) $compiler
        Write-Host "Created $feed/$id.$Version.nupkg"
    }
}

function Test-DurablePackages([string] $TempRoot, [string[]] $RestoreOptions) {
    $checks = Join-Path $TempRoot 'protocol'
    $images = Join-Path $checks 'machine-images'
    $durable = Join-Path $checks 'durable'
    $null = New-Item -ItemType Directory -Path $images, $durable
    Copy-Item -LiteralPath "$embed/Directory.Build.props" -Destination $checks
    foreach ($name in 'machine-images', 'durable') {
        Get-ChildItem -LiteralPath "$embed/tests/$name" -File |
            Where-Object Extension -In '.csproj', '.cs', '.ts' |
            Copy-Item -Destination "$checks/$name"
    }
    foreach ($id in $optional) {
        Copy-Item -LiteralPath "$feed/$id.$Version.nupkg" -Destination "$TempRoot/feed"
    }
    $sample = "$TempRoot/store/examples/durable/Approval.csproj"
    [IO.Compression.ZipFile]::ExtractToDirectory("$feed/Caldril.Durable.Files.$Version.nupkg", "$TempRoot/store")
    foreach ($projectFile in "$images/Images.csproj", "$durable/DurableChecks.csproj", $sample) {
        Invoke-Logged dotnet (@('restore', $projectFile, "-p:CaldrilVersion=$Version") + $RestoreOptions) $TempRoot
        Invoke-Logged dotnet @('build', $projectFile, '-c', 'Release', '--no-restore', "-p:CaldrilVersion=$Version") $TempRoot
    }

    # Each segment runs in a fresh process. Compare the exact trace and all counters.
    $imageRunner = "$images/bin/Release/net10.0/Images.dll"
    $guests = "$TempRoot/guests"
    Invoke-Logged dotnet @($imageRunner, 'package', $guests) $TempRoot
    $reference = & dotnet $imageRunner package $guests 99
    if ($LASTEXITCODE) { throw 'The uninterrupted guest failed.' }
    $actual = foreach ($stop in 2, 3, 0) {
        & dotnet $imageRunner package $guests $stop
        if ($LASTEXITCODE) { throw "Image handoff failed at $stop." }
    }
    if (($actual -join '|') -cne ($reference -join '|')) { throw 'The handoff changed the trace or accounting.' }

    $runner = "$durable/bin/Release/net10.0/DurableChecks.dll"
    Invoke-Logged dotnet @($runner, 'memory', 'files') $TempRoot
    foreach ($step in 'start', 'claim', 'recover', 'finish') {
        & dotnet $runner worker files example $step "$TempRoot/store-checks"
        $exitCode = $LASTEXITCODE
        $expected = switch ($step) { 'start' { 61 } 'claim' { 62 } default { 0 } }
        if ($exitCode -ne $expected) { throw "Worker $step exited with $exitCode, expected $expected." }
    }
    $app = Join-Path (Split-Path -Parent $sample) 'bin/Release/net10.0/Approval.dll'
    foreach ($action in 'start', 'approve', 'approve') {
        $output = & dotnet $app $action expense "$TempRoot/approvals"
        if ($LASTEXITCODE -or ($action -eq 'approve' -and $output -notcontains 'Approved total = 1234')) {
            throw "Approval example failed. $output"
        }
        $output | Write-Host
    }
    Write-Host 'Passed image handoff, durable execution and worker restart tests.'
}

function Test-EmbeddingPackage {
    $package = "$feed/Caldril.$Version.nupkg"
    if (!(Test-Path -LiteralPath $package)) { throw "Missing $package. Run embedding.build --mode pack first." }
    $temp = [IO.Directory]::CreateTempSubdirectory('caldril-consumer-').FullName
    Write-Host "Testing $package in $temp"
    $unpack = Join-Path $temp 'package'
    [IO.Compression.ZipFile]::ExtractToDirectory($package, $unpack)
    $example = "$unpack/examples/dotnet/Example.csproj"
    $checks = "$temp/checks/Checks.csproj"
    $native = "$unpack/examples/native"
    $null = New-Item -ItemType Directory -Path "$temp/checks", "$temp/native", "$temp/feed"
    Copy-Item -LiteralPath $package -Destination "$temp/feed"
    Copy-Item -LiteralPath "$embed/tests/dotnet/Checks.csproj", "$embed/tests/dotnet/Program.cs" -Destination "$temp/checks"
    Copy-Item -LiteralPath "$embed/tests/native/test.c", "$embed/tests/native/test.cpp" -Destination "$temp/native"
    Copy-Item -LiteralPath "$compiler/global.json" -Destination $temp

    # Feed and cache contain no other Caldril versions. Exercise the single
    # PackageReference, including the generator and default RID resolution.
    $isolated = @('--source', "$temp/feed", '--packages', "$temp/cache",
        '-p:RestoreAdditionalProjectSources=', '-p:RestoreFallbackFolders=', '-p:NuGetAudit=false')
    Invoke-Logged dotnet (@('restore', $example) + $isolated) $temp
    Invoke-Logged dotnet @('run', '--project', $example, '-c', 'Release', '--no-restore') $temp
    Invoke-Logged dotnet (@('restore', $checks, "-p:CaldrilVersion=$Version") + $isolated) $temp
    Invoke-Logged dotnet @('run', '--project', $checks, '-c', 'Release', '--no-restore',
        "-p:CaldrilVersion=$Version", '--', "$temp/managed.ts") $temp
    if ([IO.File]::ReadAllText("$temp/managed.ts") -cne [IO.File]::ReadAllText("$native/catalog.ts")) {
        throw 'The guest modules from JSON and the C# service interface differ.'
    }
    # The installed analyzer must refuse a method that has no guest wire type.
    '[Caldril.GuestService("invalid")] public interface IInvalid { [Caldril.Read] object Read(); }' |
        Set-Content -LiteralPath "$temp/checks/Invalid.cs"
    Push-Location $temp
    try {
        $negative = & dotnet build $checks -c Release --no-restore "-p:CaldrilVersion=$Version" 2>&1
        if (!$LASTEXITCODE -or ($negative -join ' ') -notmatch 'error CAL001') {
            throw "Expected diagnostic CAL001 for an unsupported signature. $negative"
        }
        Write-Host 'PASS invalid service signature refused with CAL001'
    }
    finally { Pop-Location }
    Invoke-Logged dotnet @("$unpack/tools/net10.0/any/caldril-servicegen.dll",
        '--contracts', "$unpack/examples/contracts", '--embedding', $native, '--check') $temp

    # Compile both C17 and C++17 hosts using only the extracted package.
    Invoke-Logged cmake @('-S', $native, '-B', "$temp/build", '-G', 'Ninja Multi-Config',
        "-DCALDRIL_TEST_DIR=$temp/native") $temp
    Invoke-Logged cmake @('--build', "$temp/build", '--config', 'Release', '--parallel', '2') $temp
    Invoke-Logged ctest @('--test-dir', "$temp/build", '--build-config', 'Release', '--timeout', '90',
        '--no-tests=error', '--output-on-failure', '--verbose') $temp

    Test-DurablePackages $temp $isolated

    # The host's own Native AOT publish also needs the SDK's ILCompiler
    # and runtime packs. Restore those using the normal SDK sources.
    $aot = Join-Path $temp 'aot'
    $sources = "$temp/feed"
    if ($env:RestoreAdditionalProjectSources) { $sources += '%3B' + $env:RestoreAdditionalProjectSources.Replace(';', '%3B') }
    Invoke-Logged dotnet (@('publish', $example, '-c', 'Release', '-r', $rid, '-o', $aot, '-p:PublishAot=true',
        '-p:InvariantGlobalization=true', "-p:RestoreAdditionalProjectSources=$sources", "-p:RestorePackagesPath=$temp/cache",
        '-p:NuGetAudit=false') + $nativeFlags) $temp
    $engines = @(Get-ChildItem -LiteralPath $aot -File -Recurse | Where-Object { $_.Name -match '^(lib)?caldril_(compiler|host)\.(dll|so)$' })
    if ($engines.Count -ne 2) { throw 'Expected exactly one native compiler and VM pair after publishing.' }
    foreach ($engine in $engines) {
        $expected = "$unpack/runtimes/$rid/native/$($engine.Name)"
        if ((Get-FileHash $expected).Hash -ne (Get-FileHash $engine.FullName).Hash) {
            throw "Unexpected native binary $($engine.Name) for $rid."
        }
    }
    Invoke-Logged -FilePath (Join-Path $aot (Get-ExecutableName 'Example')) -WorkingDirectory $temp
    # Save from managed .NET, then resume and redeliver in two fresh Native AOT processes.
    $approval = "$temp/store/examples/durable"
    $data = Join-Path $temp 'approvals'
    Invoke-Logged dotnet @("$approval/bin/Release/net10.0/Approval.dll", 'start', 'aot-handoff', $data) $temp
    $published = Join-Path $temp 'approval-aot'
    Invoke-Logged dotnet (@('publish', "$approval/Approval.csproj", '-c', 'Release', '-r', $rid,
        '-o', $published, '-p:PublishAot=true', '-p:InvariantGlobalization=true',
        "-p:RestoreAdditionalProjectSources=$sources", "-p:RestorePackagesPath=$temp/cache",
        "-p:CaldrilVersion=$Version", '-p:NuGetAudit=false') + $nativeFlags) $temp
    $app = Join-Path $published (Get-ExecutableName 'Approval')
    foreach ($status in 'Accepted', 'Duplicate') {
        $output = & $app decline aot-handoff $data
        if ($LASTEXITCODE -or $output -notcontains $status -or $output -notcontains 'Approved total = 0') {
            throw "Native AOT approval handoff failed. $output"
        }
        $output | Write-Host
    }
    Write-Host "Passed package consumers for $rid."
}

switch ($Mode) {
    'native' { Build-NativeAssets }
    'pack'   { New-EmbeddingPackage }
    'test'   { Test-EmbeddingPackage }
}
