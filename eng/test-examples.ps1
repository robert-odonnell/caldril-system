[CmdletBinding()]
param(
    [string] $BinPath,

    [ValidateRange(1, 300)]
    [int] $TimeoutSeconds = 60
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$global:LASTEXITCODE = 0

function Invoke-CapturedProcess {
    param(
        [Parameter(Mandatory)]
        [string] $FilePath,

        [Parameter(Mandatory)]
        [string[]] $Arguments,

        [Parameter(Mandatory)]
        [string] $WorkingDirectory,

        [string] $StandardInput = "",

        [Parameter(Mandatory)]
        [int] $TimeoutSeconds
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FilePath
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    $startInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
    foreach ($argument in $Arguments) {
        $startInfo.ArgumentList.Add($argument)
    }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) {
            throw "Could not start '$FilePath'."
        }

        $standardOutput = $process.StandardOutput.ReadToEndAsync()
        $standardError = $process.StandardError.ReadToEndAsync()
        if ($StandardInput.Length -gt 0) {
            $process.StandardInput.Write($StandardInput)
        }
        $process.StandardInput.Close()

        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill($true)
            $process.WaitForExit()
            throw "Process '$FilePath' did not exit within $TimeoutSeconds seconds."
        }

        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            StandardOutput = $standardOutput.GetAwaiter().GetResult()
            StandardError = $standardError.GetAwaiter().GetResult()
        }
    }
    finally {
        $process.Dispose()
    }
}

function Assert-Inventory {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $Expected,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]] $Actual,

        [Parameter(Mandatory)]
        [string] $Kind
    )

    $expectedSorted = @($Expected | Sort-Object)
    $actualSorted = @($Actual | Sort-Object)
    $separator = [Environment]::NewLine
    if ([string]::Join($separator, $expectedSorted) -ne
        [string]::Join($separator, $actualSorted)) {
        throw (
            "The example $Kind manifest is stale." +
            $separator +
            "Expected: $([string]::Join(', ', $expectedSorted))" +
            $separator +
            "Actual: $([string]::Join(', ', $actualSorted))")
    }
}

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$examplesRoot = Join-Path $repositoryRoot "examples"
if ([string]::IsNullOrWhiteSpace($BinPath)) {
    $BinPath = Join-Path $repositoryRoot "bin"
}
$binRoot = [IO.Path]::GetFullPath($BinPath)
# The packaged layout is the same on every platform; only executables differ.
$executableSuffix = if ($IsWindows) { ".exe" } else { "" }
$compilerPath = Join-Path $binRoot "caldril-compile$executableSuffix"
$runnerPath = Join-Path $binRoot "caldril-run$executableSuffix"
$modulePath = Join-Path $binRoot "std"
foreach ($requiredPath in @(
        $compilerPath,
        $runnerPath,
        (Join-Path $modulePath "Caldril.TypeScript.Runtime.rhil"))) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw "Packaged prerequisite '$requiredPath' was not found. Run eng/build-windows.ps1 (Windows) or eng/build-linux.sh (Linux) first."
    }
}

$lineEnd = [Environment]::NewLine
# The cases are data (examples/examples.json).
$caseTable = Get-Content -LiteralPath (Join-Path $examplesRoot "examples.json") -Raw | ConvertFrom-Json
function ConvertTo-ExampleCase {
    param([Parameter(Mandatory)] $Entry)
    [pscustomobject]@{
        Name = $Entry.name
        Input = $Entry.input
        Libraries = @($Entry.PSObject.Properties['libraries']?.Value | Where-Object { $_ })
        StandardInput = ([string] $Entry.stdin).Replace("`n", $lineEnd)
        ExpectedOutput = @($Entry.expectedOutput)
    }
}
$sourceCases = @($caseTable.sources | ForEach-Object { ConvertTo-ExampleCase $_ })
$projectCases = @($caseTable.projects | ForEach-Object { ConvertTo-ExampleCase $_ })

$sourceInventoryParameters = @{
    Expected = @($sourceCases | ForEach-Object Input)
    Actual = @(Get-ChildItem -LiteralPath $examplesRoot -Filter "*.ts" -File |
        Select-Object -ExpandProperty Name)
    Kind = "source"
}
Assert-Inventory @sourceInventoryParameters
# A project can be a runnable example or a library shared by examples.
$libraryProjects = @($sourceCases + $projectCases | ForEach-Object { $_.Libraries } | Sort-Object -Unique)
$projectInventoryParameters = @{
    Expected = @($projectCases | ForEach-Object Input) + $libraryProjects
    Actual = @(Get-ChildItem -LiteralPath $examplesRoot -Filter "*.rproj" -File -Recurse |
        ForEach-Object { [IO.Path]::GetRelativePath($examplesRoot, $_.FullName).Replace('\', '/') })
    Kind = "project"
}
Assert-Inventory @projectInventoryParameters

$temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$temporaryPrefix = $temporaryRoot.TrimEnd(
    [IO.Path]::DirectorySeparatorChar,
    [IO.Path]::AltDirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
$workLeaf = "caldril-packaged-examples-$([Guid]::NewGuid().ToString('N'))"
$workRoot = [IO.Path]::GetFullPath((Join-Path $temporaryRoot $workLeaf))
if (-not $workRoot.StartsWith($temporaryPrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to use unexpected example work directory '$workRoot'."
}

New-Item -ItemType Directory -Path $workRoot | Out-Null
try {
    $results = [Collections.Generic.List[object]]::new()
    foreach ($case in @($sourceCases) + @($projectCases)) {
        $caseRoot = Join-Path $workRoot $case.Name
        $compileRoot = Join-Path $caseRoot "compile"
        $runRoot = Join-Path $caseRoot "run"
        New-Item -ItemType Directory -Path $compileRoot | Out-Null
        New-Item -ItemType Directory -Path $runRoot | Out-Null

        $runtimeModule = Join-Path $runRoot "$($case.Name).rmod"
        $references = @()
        # Resolve a project's object files in the same bin directory as the editor.
        $isProject = $case.Input.EndsWith(".rproj", [StringComparison]::OrdinalIgnoreCase)
        $sourceRoot = $examplesRoot
        $outputRoot = $compileRoot
        if ($isProject) {
            $sourceRoot = Join-Path $caseRoot "source"
            $outputRoot = Join-Path $sourceRoot "bin"
            New-Item -ItemType Directory -Path $outputRoot | Out-Null
            foreach ($file in Get-ChildItem -LiteralPath $examplesRoot -File -Recurse |
                    Where-Object Extension -In ".ts", ".rproj") {
                $copy = Join-Path $sourceRoot ([IO.Path]::GetRelativePath($examplesRoot, $file.FullName))
                New-Item -ItemType Directory -Path (Split-Path $copy) -Force | Out-Null
                Copy-Item -LiteralPath $file.FullName -Destination $copy
            }
        }
        foreach ($source in $case.Libraries + @($case.Input)) {
            $inputPath = Join-Path $sourceRoot $source
            $name = if ($source -eq $case.Input) { $case.Name } else { [IO.Path]::GetFileNameWithoutExtension($source) }
            $isEntry = $source -eq $case.Input
            $compiledModule = Join-Path $outputRoot $(if ($isEntry) { "$name.rmod" } else { "$name.rhil" })
            $compileParameters = @{
                FilePath = $compilerPath
                Arguments = @("compile", $inputPath, "--level", "4", "--output", $compiledModule) + $references
                WorkingDirectory = $compileRoot
                TimeoutSeconds = $TimeoutSeconds
            }
            $compile = Invoke-CapturedProcess @compileParameters
            if ($compile.ExitCode -ne 0 -or
                -not (Test-Path -LiteralPath $compiledModule -PathType Leaf)) {
                throw (
                    "Compilation failed for '$source' with exit code $($compile.ExitCode)." +
                    $lineEnd +
                    "stdout:" + $lineEnd + $compile.StandardOutput +
                    $lineEnd +
                    "stderr:" + $lineEnd + $compile.StandardError)
            }
            # The linked program runs without its compile-time inputs.
            if ($isEntry) { Copy-Item -LiteralPath $compiledModule -Destination $runRoot }
            elseif (-not $isProject) { $references += @("--reference", $compiledModule) }
        }

        $runParameters = @{
            FilePath = $runnerPath
            Arguments = @($runtimeModule, "--allow", "all")
            WorkingDirectory = $runRoot
            StandardInput = $case.StandardInput
            TimeoutSeconds = $TimeoutSeconds
        }
        $run = Invoke-CapturedProcess @runParameters
        if ($run.ExitCode -ne 0) {
            throw (
                "Execution failed for '$($case.Input)' with exit code $($run.ExitCode)." +
                $lineEnd +
                "stdout:" + $lineEnd + $run.StandardOutput +
                $lineEnd +
                "stderr:" + $lineEnd + $run.StandardError)
        }
        if ($run.StandardError.Length -ne 0) {
            throw "Execution of '$($case.Input)' wrote stderr:$lineEnd$($run.StandardError)"
        }
        foreach ($expected in $case.ExpectedOutput) {
            if (-not $run.StandardOutput.Contains($expected, [StringComparison]::Ordinal)) {
                throw (
                    "Execution of '$($case.Input)' did not produce '$expected'." +
                    $lineEnd +
                    "stdout:" + $lineEnd + $run.StandardOutput)
            }
        }

        $results.Add([pscustomobject]@{
            Case = $case.Name
            Compile = "PASS"
            Execute = "PASS"
        })
    }

    $results | Format-Table -AutoSize
    Write-Host "Packaged examples passed: $($results.Count)/$($results.Count)."
}
finally {
    if (Test-Path -LiteralPath $workRoot) {
        if (-not $workRoot.StartsWith(
                $temporaryPrefix,
                [StringComparison]::OrdinalIgnoreCase)) {
            throw "Refusing to remove unexpected example work directory '$workRoot'."
        }
        Remove-Item -LiteralPath $workRoot -Recurse -Force
    }
}
