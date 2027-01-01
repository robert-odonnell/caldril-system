[CmdletBinding()]
param(
    # Install the wasm-tools workload when it is missing (needs an elevated shell
    # when .NET lives under Program Files).
    [switch] $InstallWorkload
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Checks the Windows toolchain: Visual Studio (18, or any with the x64 Visual
# C++ tools) and its CMake and Ninja, the .NET SDK components/caldril-compiler/global.json
# accepts with the wasm-tools workload (Emscripten), Node 24 and PowerShell 7.
# Visual Studio and the SDK are installed by their own installers, so this
# reports rather than installs them.
if (-not $IsWindows) { throw 'This checks the Windows toolchain; on Linux run scripts/setup/linux.sh.' }

$missing = [Collections.Generic.List[string]]::new()
function Show-Item([string] $Name, [string] $State) { Write-Host ('  {0,-28} {1}' -f $Name, $State) }

Write-Host 'Windows toolchain:'
Write-Host "  PowerShell                   $($PSVersionTable.PSVersion)"
if ($PSVersionTable.PSVersion.Major -lt 7) { $missing.Add('PowerShell 7') }

try {
    $installation = Enter-VisualStudioEnvironment
    $version = if ($env:VisualStudioVersion) { $env:VisualStudioVersion } else { 'unknown' }
    Show-Item 'Visual Studio' "$version at $installation"
    $clBanner = (& cl.exe 2>&1 | Select-Object -First 1) -replace '\s+$', ''
    Show-Item 'Visual C++' $clBanner
    if ($version -notmatch '^18\.') {
        Write-Warning "Visual Studio ${version}: the repository is built and tested with Visual Studio 18 (2026)."
    }
    foreach ($tool in @('cmake', 'ninja')) {
        $command = Get-Command $tool -ErrorAction SilentlyContinue
        if ($null -eq $command) { Show-Item $tool 'missing'; $missing.Add($tool) }
        else { Show-Item $tool ((& $tool --version | Select-Object -First 1) + " ($($command.Source))") }
    }
}
catch {
    Show-Item 'Visual Studio' "missing: $($_.Exception.Message)"
    $missing.Add('Visual Studio with the Desktop development with C++ workload')
}

$compiler = Join-Path (Get-RillRoot) 'components/caldril-compiler'
$sdk = $null
if (Get-Command 'dotnet' -ErrorAction SilentlyContinue) {
    Push-Location $compiler
    try { $sdk = & dotnet --version 2>$null; if ($LASTEXITCODE) { $sdk = $null } } finally { Pop-Location }
}
if ($sdk) { Show-Item '.NET SDK' $sdk }
else {
    Show-Item '.NET SDK' 'missing, or none that components/caldril-compiler/global.json accepts'
    $missing.Add('.NET 10 SDK (https://dotnet.microsoft.com/download/dotnet/10.0)')
}

$hasWorkload = $false
if ($sdk) {
    Push-Location $compiler
    try { $hasWorkload = [bool](& dotnet workload list | Select-String -Pattern '^\s*wasm-tools\s') } finally { Pop-Location }
    if (-not $hasWorkload -and $InstallWorkload) {
        Invoke-Logged -FilePath 'dotnet' -Arguments @('workload', 'install', 'wasm-tools') -WorkingDirectory $compiler
        $hasWorkload = $true
    }
}
if ($hasWorkload) {
    $packs = Join-Path (Split-Path -Parent (Get-Command 'dotnet').Source) 'packs'
    $emscripten = Get-ChildItem -LiteralPath $packs -Directory -Filter 'Microsoft.NET.Runtime.Emscripten.*.Sdk.win-x64' -ErrorAction SilentlyContinue |
        ForEach-Object { if ($_.Name -match '^Microsoft\.NET\.Runtime\.Emscripten\.([0-9.]+)\.Sdk\.win-x64$') { [version] $Matches[1] } } |
        Sort-Object -Descending | Select-Object -First 1
    Show-Item 'wasm-tools workload' "installed (Emscripten $emscripten)"
}
else {
    Show-Item 'wasm-tools workload' 'missing (dotnet workload install wasm-tools, or -InstallWorkload)'
    $missing.Add('wasm-tools workload')
}

$node = Get-Command 'node' -ErrorAction SilentlyContinue
if ($node -and ((& node --version) -like 'v24.*')) { Show-Item 'Node' "$(& node --version) (V8 $(& node -p process.versions.v8))" }
else {
    Show-Item 'Node' 'missing or not 24'
    $missing.Add('Node 24 (https://nodejs.org)')
}

$rl = Get-Command 'rl' -ErrorAction SilentlyContinue
if ($rl) { Show-Item 'rl' "$(& rl --version) ($($rl.Source))" }
else {
    Show-Item 'rl' 'missing'
    $missing.Add('rl (clone robert-odonnell/roberts-launcher, run scripts/launcher/install.ps1 -AddToPath)')
}

if ($missing.Count -gt 0) {
    Write-Host "Missing: $($missing -join '; ')"
    exit 1
}
Write-Host 'Everything is installed.'
