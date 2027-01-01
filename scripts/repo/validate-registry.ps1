[CmdletBinding()]
param(
    # The registry to validate (default: scripts/registry.json).
    [string] $Registry,

    # Fail on scripts tagged pending whose files are still missing.
    [switch] $Strict
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Checks scripts/registry.json as caldril-launcher's REGISTRY.md describes: the
# schema; unique ids; that every referenced file exists; that each .ps1
# declares exactly the registry's parameters (PowerShell AST) and each .sh
# exactly its flags (its OPTIONS table); and that .sh files are
# executable in git with LF endings. A script tagged "pending" has files that
# another branch supplies: while they are missing that is reported, not failed,
# unless -Strict.

$root = Get-RillRoot
if (-not $Registry) { $Registry = Join-Path $root 'scripts/registry.json' }
$Registry = [IO.Path]::GetFullPath($Registry)
$registryDirectory = Split-Path -Parent $Registry
$errors = [Collections.Generic.List[string]]::new()
$notes = [Collections.Generic.List[string]]::new()

$text = [IO.File]::ReadAllText($Registry)
$document = $text | ConvertFrom-Json -AsHashtable

# Reads a key that may be absent; strict mode refuses a missing property.
function Get-Entry($Table, [string] $Key, $Default = $null) {
    if ($Table -is [Collections.IDictionary] -and $Table.Contains($Key)) { return $Table[$Key] }
    return $Default
}

# The schema and the launcher's own rules are rl's: it embeds registry.schema.json. What follows
# adds caldril-system's conventions (bash headers, rl_parse, modes, parameter and flag types).
$rl = Get-Command 'rl' -ErrorAction SilentlyContinue
if (-not $rl) {
    $errors.Add("rl is not installed (scripts/setup checks for it; build it from Cloud-Disruptor/caldril-launcher)")
}
else {
    $rlOutput = & $rl.Source validate --registry $Registry 2>&1
    if ($LASTEXITCODE -ne 0) {
        foreach ($line in $rlOutput) { $errors.Add("rl validate: $line") }
    }
}

$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $registryDirectory (Get-Entry $document 'root' '..')))

function ConvertTo-Pascal([string] $Kebab) {
    (($Kebab -split '-') | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() + $_.Substring(1) }) -join ''
}

function Get-Options($Script) { @(Get-Entry $Script 'options' @()) }

function Test-PowerShellScript($Script, [string] $Path) {
    $id = $Script['id']
    $tokens = $null
    $parseErrors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($Path, [ref] $tokens, [ref] $parseErrors)
    foreach ($parseError in $parseErrors) { $errors.Add("${id}: $Path does not parse: $($parseError.Message)") }
    $declared = @{}
    if ($ast.ParamBlock) {
        foreach ($parameter in $ast.ParamBlock.Parameters) { $declared[$parameter.Name.VariablePath.UserPath] = $parameter }
    }

    $expected = @{}
    foreach ($option in Get-Options $Script) {
        $name = ConvertTo-Pascal $option['name']
        $type = $option['type']
        $multiple = [bool] (Get-Entry $option 'multiple' $false)
        $required = [bool] (Get-Entry $option 'required' $false)
        $expected[$name] = $true
        if (-not $declared.ContainsKey($name)) {
            $errors.Add("${id}: $Path does not declare -$name")
            continue
        }
        $parameter = $declared[$name]
        $staticType = $parameter.StaticType
        if (($type -eq 'switch') -ne ($staticType -eq [switch])) {
            $errors.Add("${id}: -$name is $($staticType.Name) but the registry says $type")
        }
        if ($multiple -ne $staticType.IsArray) {
            $errors.Add("${id}: -$name is $($staticType.Name) but the registry says multiple=$multiple")
        }
        if ($type -eq 'int' -and $staticType -notin @([int], [int[]], [long], [long[]])) {
            $errors.Add("${id}: -$name is $($staticType.Name) but the registry says int")
        }
        if ($type -eq 'number' -and $staticType -notin @([double], [double[]], [decimal])) {
            $errors.Add("${id}: -$name is $($staticType.Name) but the registry says number")
        }
        if ($type -in @('string', 'path', 'enum') -and $staticType -notin @([string], [string[]])) {
            $errors.Add("${id}: -$name is $($staticType.Name) but the registry says $type")
        }
        $validateSet = $parameter.Attributes | Where-Object { $_.TypeName.Name -eq 'ValidateSet' } | Select-Object -First 1
        if ($type -eq 'enum') {
            if ($null -eq $validateSet) {
                $errors.Add("${id}: -$name has no [ValidateSet] for enum")
            }
            else {
                $values = @($validateSet.PositionalArguments | ForEach-Object { $_.Value })
                $registered = @(Get-Entry $option 'values' @())
                if ((@($values | Sort-Object) -join ',') -ne (@($registered | Sort-Object) -join ',')) {
                    $errors.Add("${id}: -$name accepts $($values -join ',') but the registry says $($registered -join ',')")
                }
            }
        }
        elseif ($null -ne $validateSet) {
            $errors.Add("${id}: -$name has a [ValidateSet] but the registry says $type, not enum")
        }
        $mandatory = [bool] ($parameter.Attributes | Where-Object {
                $_.TypeName.Name -eq 'Parameter' -and ($_.NamedArguments | Where-Object { $_.ArgumentName -eq 'Mandatory' })
            })
        if ($required -ne $mandatory) {
            $errors.Add("${id}: -$name Mandatory=$mandatory but the registry says required=$required")
        }
    }
    foreach ($name in $declared.Keys) {
        if (-not $expected.ContainsKey($name)) { $errors.Add("${id}: $Path declares -$name, which the registry does not list") }
    }
}

function Test-ShellScript($Script, [string] $Path, [string] $Relative) {
    $id = $Script['id']
    $content = [IO.File]::ReadAllText($Path)
    if ($content.Contains("`r")) { $errors.Add("${id}: $Relative has CR line endings") }
    if (-not $content.StartsWith("#!/usr/bin/env bash`n")) { $errors.Add("${id}: $Relative does not start with #!/usr/bin/env bash") }

    $entry = [string] (& git -C $repositoryRoot ls-files -s -- $Relative 2>$null | Select-Object -First 1)
    $mode = if ($entry) { ($entry -split '\s+')[0] } else { $null }
    if (-not $mode) { $notes.Add("${id}: $Relative is not in git yet, so its mode was not checked") }
    elseif ($mode -ne '100755') { $errors.Add("${id}: $Relative is $mode in git, not executable (git update-index --chmod=+x)") }

    $declared = @{}
    # The OPTIONS table scripts/lib/common.sh parses: "--flag|type|help|values".
    $pattern = '(?m)^\s*"(--[a-z0-9-]+)\|([a-z]+)(\[\])?\|[^|"]*(?:\|([^"|]*))?"\s*$'
    foreach ($match in [regex]::Matches($content, $pattern)) {
        if ($match.Groups[2].Value -eq 'help') { continue }
        $declared[$match.Groups[1].Value] = [pscustomobject] @{
            Type = $match.Groups[2].Value
            Multiple = $match.Groups[3].Success
            Values = @($match.Groups[4].Value.Trim() -split '\s+' | Where-Object { $_ })
        }
    }
    $declaredTypes = $true
    if ($declared.Count -eq 0 -and $content -notmatch '(?m)^\s*rl_parse\s+"\$@"') {
        # A script that parses its own flags (as the launcher's do): take the
        # flags from its case arms, which gives the set but not the types.
        $declaredTypes = $false
        foreach ($arm in [regex]::Matches($content, '(?m)^\s*((?:--[a-z0-9-]+\|?)+|(?:-[a-z]\|)?(?:--[a-z0-9-]+))\)')) {
            foreach ($flag in ($arm.Groups[1].Value -split '\|')) {
                if ($flag -like '--*' -and $flag -ne '--help') {
                    $declared[$flag] = [pscustomobject] @{ Type = $null; Multiple = $false; Values = @() }
                }
            }
        }
    }
    elseif ($content -notmatch '(?m)^\s*rl_parse\s+"\$@"') { $errors.Add("${id}: $Relative never calls rl_parse `"`$@`"") }

    $expected = @{}
    foreach ($option in Get-Options $Script) {
        $flag = "--$($option['name'])"
        $type = $option['type']
        $multiple = [bool] (Get-Entry $option 'multiple' $false)
        $expected[$flag] = $true
        if (-not $declared.ContainsKey($flag)) { $errors.Add("${id}: $Relative does not handle $flag"); continue }
        $shell = $declared[$flag]
        if (-not $declaredTypes) { continue }
        if ($shell.Type -ne $type) { $errors.Add("${id}: $flag is $($shell.Type) in $Relative but $type in the registry") }
        if ($shell.Multiple -ne $multiple) { $errors.Add("${id}: $flag multiple=$($shell.Multiple) in $Relative but $multiple in the registry") }
        $registered = @(Get-Entry $option 'values' @())
        if ($type -eq 'enum' -and ((@($shell.Values | Sort-Object) -join ',') -ne (@($registered | Sort-Object) -join ','))) {
            $errors.Add("${id}: $flag accepts $($shell.Values -join ',') in $Relative but $($registered -join ',') in the registry")
        }
    }
    foreach ($flag in $declared.Keys) {
        if (-not $expected.ContainsKey($flag)) { $errors.Add("${id}: $Relative handles $flag, which the registry does not list") }
    }
}

$ids = @{}
foreach ($script in @(Get-Entry $document 'scripts' @())) {
    $id = $script['id']
    if ($ids.ContainsKey($id)) { $errors.Add("duplicate id '$id'") }
    $ids[$id] = $true
    $pending = @(Get-Entry $script 'tags' @()) -contains 'pending'

    $optionNames = @{}
    foreach ($option in Get-Options $script) {
        if ($optionNames.ContainsKey($option['name'])) { $errors.Add("${id}: duplicate option '$($option['name'])'") }
        $optionNames[$option['name']] = $true
    }
    foreach ($example in @(Get-Entry $script 'examples' @())) {
        foreach ($key in $example['args'].Keys) {
            if (-not $optionNames.ContainsKey($key)) { $errors.Add("${id}: example '$($example['title'])' names unknown option '$key'") }
        }
    }
    $platforms = @(Get-Entry $script 'platforms' @())
    if ($platforms.Count -gt 1 -and -not ((Get-Entry $script 'ps1') -and (Get-Entry $script 'sh'))) {
        $errors.Add("${id}: runs on $($platforms -join ' and ') but lacks a .ps1 or .sh")
    }

    foreach ($kind in @('ps1', 'sh')) {
        $relative = Get-Entry $script $kind
        if (-not $relative) { continue }
        $path = Join-Path $repositoryRoot $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            if ($pending -and -not $Strict) { $notes.Add("${id}: $relative is pending (supplied by another branch)") }
            else { $errors.Add("${id}: $relative does not exist") }
            continue
        }
        if ($pending) { $notes.Add("${id}: $relative exists; the script need no longer be tagged pending") }
        if ($kind -eq 'ps1') { Test-PowerShellScript $script $path }
        else { Test-ShellScript $script $path $relative }
    }
}

foreach ($note in $notes) { Write-Host "note: $note" }
if ($errors.Count -gt 0) {
    foreach ($problem in $errors) { Write-Host "error: $problem" }
    Write-Host "$Registry is invalid: $($errors.Count) problem(s)."
    exit 1
}
Write-Host "$Registry is valid: $($ids.Count) scripts."
