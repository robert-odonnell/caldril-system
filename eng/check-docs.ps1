[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "documents.ps1")
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$specRoot = (Resolve-Path (Join-Path $repositoryRoot "spec")).Path
$terminalRegistryPath = Join-Path $specRoot "00-governance\terminal-chapters.json"
# A component (components/<name>) may carry the specification it implements in
# its own spec/ folder, laid out in parts like this one.
$specRoots = @($specRoot) + @(
    Get-ChildItem -LiteralPath (Join-Path $repositoryRoot "components") -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName "spec" } |
        Where-Object { Test-Path -LiteralPath $_ } |
        Sort-Object
)
$failures = [System.Collections.Generic.List[string]]::new()

function Add-Failure {
    param([Parameter(Mandatory)][string] $Message)

    $failures.Add($Message)
}

function Get-RelativePath {
    param([Parameter(Mandatory)][string] $Path)

    [System.IO.Path]::GetRelativePath($repositoryRoot, $Path).Replace("\", "/")
}

# Each document's text, read once. One that is not well formed is a failure and reads as empty.
$documentTexts = @{}
function Read-Document {
    param([Parameter(Mandatory)][string] $Path)

    if (-not $documentTexts.ContainsKey($Path)) {
        try { $documentTexts[$Path] = Get-DocumentText $Path }
        catch {
            Add-Failure "$(Get-RelativePath $Path): not a well-formed document ($($_.Exception.Message))"
            $documentTexts[$Path] = ""
        }
    }
    return $documentTexts[$Path]
}

function Get-FrontMatter {
    param([Parameter(Mandatory)][string] $Path)

    $lines = (Read-Document $Path).Split("`n")
    if ($lines.Count -eq 0 -or $lines[0] -ne "---") {
        return $null
    }

    $end = -1
    for ($index = 1; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -eq "---") {
            $end = $index
            break
        }
    }

    if ($end -lt 0) {
        return $null
    }

    $fields = @{}
    $lists = @{}
    $currentList = $null

    for ($index = 1; $index -lt $end; $index++) {
        $line = $lines[$index]
        if ($line -match "^(?<key>[A-Za-z][A-Za-z0-9-]*):\s*(?<value>.*)$") {
            $key = $Matches.key
            $value = $Matches.value.Trim()
            $currentList = $null

            if ($value.Length -eq 0) {
                $lists[$key] = [System.Collections.Generic.List[string]]::new()
                $currentList = $key
            }
            else {
                $fields[$key] = $value.Trim('"', "'")
            }
            continue
        }

        if ($null -ne $currentList -and $line -match "^\s+-\s+(?<value>.+?)\s*$") {
            $lists[$currentList].Add($Matches.value.Trim('"', "'"))
        }
    }

    [pscustomobject]@{
        Fields = $fields
        Lists = $lists
    }
}

function Get-MetadataList {
    param(
        [Parameter(Mandatory)] $Metadata,
        [Parameter(Mandatory)][string] $Name,
        [Parameter(Mandatory)][string] $Path
    )

    if ($Metadata.Lists.ContainsKey($Name)) {
        return $Metadata.Lists[$Name]
    }

    if ($Metadata.Fields.ContainsKey($Name)) {
        if ($Metadata.Fields[$Name] -eq "[]") {
            return @()
        }

        Add-Failure "$(Get-RelativePath $Path): '$Name' must be a list"
    }

    return @()
}

function Get-LocalLinks {
    param([Parameter(Mandatory)][string] $Path)

    $content = Read-Document $Path
    $matches = [regex]::Matches(
        $content,
        '!?' + '\[[^\]]*\]' + '\(' + '(?<target><[^>]+>|[^)\s]+)' + '(?:\s+"[^"]*")?' + '\)')

    foreach ($match in $matches) {
        $target = $match.Groups["target"].Value.Trim('<', '>')
        if ($target.StartsWith("#") -or $target -match "^[A-Za-z][A-Za-z0-9+.-]*:") {
            continue
        }

        $pathOnly = ($target -split "#", 2)[0]
        $pathOnly = ($pathOnly -split "\?", 2)[0]
        if ([string]::IsNullOrWhiteSpace($pathOnly)) {
            continue
        }

        try {
            $decoded = [System.Uri]::UnescapeDataString($pathOnly)
            [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $Path) $decoded))
        }
        catch {
            Add-Failure "$(Get-RelativePath $Path): invalid link target '$target'"
        }
    }
}

$allowedSpecEntries = @(
    "00-governance",
    "40-compiler",
    "50-virtual-machine",
    "60-contracts-and-host-profiles",
    "README.html"
)

foreach ($entry in Get-ChildItem -LiteralPath $specRoot -Force) {
    if ($entry.Name -notin $allowedSpecEntries) {
        Add-Failure "spec/$($entry.Name): unexpected top-level spec entry"
    }
}

foreach ($requiredEntry in $allowedSpecEntries) {
    if (-not (Test-Path -LiteralPath (Join-Path $specRoot $requiredEntry))) {
        Add-Failure "spec/${requiredEntry}: required spec entry is missing"
    }
}

$documents = @(
    $specRoots | ForEach-Object { Get-DocumentFiles $_ } |
        Sort-Object FullName
)
$distributedDocuments = @(
    Get-DocumentFiles $repositoryRoot |
        Where-Object {
            $_.FullName -notmatch '[\\/](engineering|\.git|bin|obj|artifacts|build|\.dotnet|\.nuget|node_modules|\.scratch)[\\/]'
        } |
        Sort-Object FullName
)
$chapterDocuments = @(
    $documents | Where-Object { $_.FullName -ne (Join-Path $specRoot "README.html") }
)
$metadataByPath = @{}
$pathById = @{}
$pathByRuleId = @{}
$ruleIdsByPath = @{}
$clauseCountByRuleId = @{}
$terminalStateByKey = @{}
$requiredFields = @(
    "id",
    "title",
    "part",
    "authority",
    "version",
    "conformance",
    "replaces",
    "depends-on"
)
$allowedAuthorities = @("DRAFT", "APPROVED", "NORMATIVE", "LEGACY")
$allowedConformance = @("NONE", "PARTIAL", "VERIFIED", "NOT-REQUIRED")
$partByDirectory = @{
    "00-governance" = "governance"
    "30-parser-generation" = "parser-generation"
    "40-compiler" = "compiler"
    "50-virtual-machine" = "virtual-machine"
    "60-contracts-and-host-profiles" = "contracts-and-host-profiles"
}

foreach ($document in $chapterDocuments) {
    $relativePath = Get-RelativePath $document.FullName
    $metadata = Get-FrontMatter $document.FullName
    if ($null -eq $metadata) {
        Add-Failure "${relativePath}: missing or unterminated front matter"
        continue
    }

    $metadataByPath[$document.FullName] = $metadata
    foreach ($field in $requiredFields) {
        $hasScalar = $metadata.Fields.ContainsKey($field)
        $hasList = $metadata.Lists.ContainsKey($field)
        if (-not $hasScalar -and -not $hasList) {
            Add-Failure "${relativePath}: front matter is missing '$field'"
        }
        elseif ($hasScalar -and [string]::IsNullOrWhiteSpace($metadata.Fields[$field])) {
            Add-Failure "${relativePath}: front matter field '$field' is empty"
        }
    }

    if (-not $metadata.Fields.ContainsKey("id")) {
        continue
    }

    $id = $metadata.Fields["id"]
    if ($id -notmatch '^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+$') {
        Add-Failure "${relativePath}: invalid chapter id '$id'"
    }
    if ($pathById.ContainsKey($id)) {
        Add-Failure "${relativePath}: duplicate chapter id '$id' (also used by $(Get-RelativePath $pathById[$id]))"
    }
    else {
        $pathById[$id] = $document.FullName
    }

    if ($metadata.Fields.ContainsKey("version") -and
        $metadata.Fields["version"] -notmatch '^[0-9]+\.[0-9]+$') {
        Add-Failure "${relativePath}: version must use major.minor form"
    }

    $documentRoot = $specRoots | Where-Object { $document.FullName.StartsWith($_ + [System.IO.Path]::DirectorySeparatorChar) } | Select-Object -Last 1
    $relativeToSpec = [System.IO.Path]::GetRelativePath($documentRoot, $document.FullName)
    $partDirectory = ($relativeToSpec -split '[\\/]', 2)[0]
    if ($partByDirectory.ContainsKey($partDirectory) -and
        $metadata.Fields.ContainsKey("part") -and
        $metadata.Fields["part"] -ne $partByDirectory[$partDirectory]) {
        Add-Failure "${relativePath}: part '$($metadata.Fields["part"])' does not match directory '$partDirectory'"
    }

    $content = Read-Document $document.FullName
    $titleHeading = [regex]::Match($content, '(?m)^# (?<title>.+?)\s*$')
    if (-not $titleHeading.Success) {
        Add-Failure "${relativePath}: missing level-one title"
    }
    elseif ($metadata.Fields.ContainsKey("title") -and
        $titleHeading.Groups["title"].Value -ne $metadata.Fields["title"]) {
        Add-Failure "${relativePath}: title heading does not match front matter title"
    }

    if ($metadata.Fields.ContainsKey("authority")) {
        $authority = $metadata.Fields["authority"]
        if ($authority -notin $allowedAuthorities) {
            Add-Failure "${relativePath}: invalid authority '$authority'"
        }

        if ($authority -ne "DRAFT" -and $content -match "(?m)^## Open decisions\s*$") {
            Add-Failure "${relativePath}: only DRAFT chapters may contain an Open decisions section"
        }

        if ($authority -eq "NORMATIVE" -and
            $metadata.Fields["conformance"] -ne "NOT-REQUIRED") {
            if ($content -notmatch "(?m)^## Conformance\s*$") {
                Add-Failure "${relativePath}: NORMATIVE chapters require a Conformance section"
            }
            elseif ($content -notmatch "(?m)^\|\s*Rule\s*\|\s*Evidence\s*\|\s*Level\s*\|") {
                Add-Failure "${relativePath}: NORMATIVE conformance must use a Rule/Evidence/Level table"
            }
        }
    }

    if ($metadata.Fields.ContainsKey("conformance")) {
        $conformance = $metadata.Fields["conformance"]
        if ($conformance -notin $allowedConformance) {
            Add-Failure "${relativePath}: invalid conformance '$conformance'"
        }
    }

    if ($metadata.Fields.ContainsKey("authority") -and
        $metadata.Fields.ContainsKey("conformance") -and
        $metadata.Fields["authority"] -eq "NORMATIVE" -and
        $metadata.Fields["conformance"] -notin @("VERIFIED", "NOT-REQUIRED")) {
        Add-Failure ("${relativePath}: NORMATIVE authority requires VERIFIED conformance, " +
            "or NOT-REQUIRED for a chapter that states no rules")
    }
}

foreach ($document in $chapterDocuments) {
    $relativePath = Get-RelativePath $document.FullName
    $content = Read-Document $document.FullName
    $ruleIds = [System.Collections.Generic.List[string]]::new()
    $ruleMatches = [regex]::Matches(
        $content,
        '(?m)^### (?<id>[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*-(?:\d{3}|[0-9A-HJKMNP-TV-Z]{26}))\s+—')

    foreach ($ruleMatch in $ruleMatches) {
        $ruleId = $ruleMatch.Groups["id"].Value
        if ($pathByRuleId.ContainsKey($ruleId)) {
            Add-Failure "${relativePath}: duplicate rule id '$ruleId' (also used by $(Get-RelativePath $pathByRuleId[$ruleId]))"
        }
        else {
            $pathByRuleId[$ruleId] = $document.FullName
        }
        $ruleIds.Add($ruleId)
    }

    $ruleIdsByPath[$document.FullName] = $ruleIds

    # A rule's clauses are its top-level numbered items, ending at the next rule
    # or section heading (DOC-RULES-005).
    $ruleHeadings = @(
        [regex]::Matches($content, '(?m)^### (?<id>[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*-(?:\d{3}|[0-9A-HJKMNP-TV-Z]{26}))\s+—')
    )
    for ($headingIndex = 0; $headingIndex -lt $ruleHeadings.Count; $headingIndex++) {
        $heading = $ruleHeadings[$headingIndex]
        $bodyStart = $heading.Index + $heading.Length
        $bodyEnd = if ($headingIndex + 1 -lt $ruleHeadings.Count) {
            $ruleHeadings[$headingIndex + 1].Index
        }
        else {
            $nextSection = [regex]::Match($content.Substring($bodyStart), '(?m)^## ')
            if ($nextSection.Success) { $bodyStart + $nextSection.Index } else { $content.Length }
        }
        $ruleBodyText = $content.Substring($bodyStart, $bodyEnd - $bodyStart)
        $clauseCountByRuleId[$heading.Groups["id"].Value] =
            @([regex]::Matches($ruleBodyText, '(?m)^(\d+)\.\s')).Count

        # A rule's title or a clause may declare its own authority (DOC-AUTHORITY-006). A word
        # that is no state must not pass for one, and a terminal state is kept for the links below.
        $headingId = $heading.Groups["id"].Value
        $titleEnd = $ruleBodyText.IndexOf("`n")
        $title = $titleEnd -ge 0 ? $ruleBodyText.Substring(0, $titleEnd) : $ruleBodyText
        $ruleDeclaration = Get-AuthorityDeclaration $title
        $clauseTexts = Get-ClauseTexts $ruleBodyText
        $declarations = @{ $headingId = $ruleDeclaration }
        foreach ($clause in $clauseTexts.Keys) {
            $declarations["$headingId($clause)"] = Get-AuthorityDeclaration $clauseTexts[$clause]
        }
        foreach ($declared in $declarations.GetEnumerator()) {
            if ($declared.Value.Invalid) {
                Add-Failure "${relativePath}: $($declared.Key) declares '$($declared.Value.Invalid)', which is no authority state"
            }
            $state = $declared.Value.State ?? $ruleDeclaration.State
            if ($state -in @("SUPERSEDED", "WITHDRAWN")) { $terminalStateByKey[$declared.Key] = $state }
        }

        # A `Reference:` clause claims to carry no obligation of its own
        # (DOC-CONFORMANCE-006(5)). A requirement word in the same clause
        # contradicts the marker, and marking a requirement is how an
        # unimplemented rule would quietly stop being counted.
        foreach ($marked in [regex]::Matches(
                $ruleBodyText, '(?m)^(?<clause>\d+)\. Reference: (?<text>.+(?:\n +.*)*)')) {
            $requirement = [regex]::Match(
                $marked.Groups["text"].Value, '\b(must|shall|required to)\b')
            if ($requirement.Success) {
                Add-Failure ("{0}: {1}({2}) is marked Reference but states a requirement ('{3}'). A clause that binds the implementation is not a reference." -f
                    $relativePath,
                    $heading.Groups["id"].Value,
                    $marked.Groups["clause"].Value,
                    $requirement.Value)
            }
        }
    }
}

# Code links itself to the specification with `// spec: RULE[, RULE]` comments,
# and the conformance tables are generated from the ones on tests. A key that
# names no rule is a dangling reference, so it is rejected here rather than
# silently contributing no evidence.
$sourceFiles = @(
    Get-ChildItem -LiteralPath $repositoryRoot -Recurse -File -Include "*.cs", "*.cpp", "*.h", "*.hpp" |
        Where-Object {
            $_.FullName -notmatch '[\\/](bin|obj|node_modules|\.git|artifacts|build|\.dotnet|\.nuget|out|\.scratch)[\\/]'
        } |
        Sort-Object FullName
)

foreach ($sourceFile in $sourceFiles) {
    $sourceText = Get-Content -LiteralPath $sourceFile.FullName -Raw
    if ($null -eq $sourceText -or $sourceText -notmatch 'spec:') { continue }

    # The text of a string literal is not a comment.
    foreach ($specComment in [regex]::Matches(
            $sourceText,
            '(?m)^(?:[^"\r\n]|"[^"\r\n]*")*?(?://|/\*|\*)\s*spec:\s*(?<keys>(?:[^(\r\n]|\(\d+\))+?)\s*(?:\(kind:\s*(?<kind>[\w-]+)\s*\))?\s*$')) {
        foreach ($key in [regex]::Matches(
                $specComment.Groups["keys"].Value,
                '(?<rule>[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*-(?:\d{3}|[0-9A-HJKMNP-TV-Z]{26}))(?:\((?<clause>\d+)\))?')) {
            $ruleId = $key.Groups["rule"].Value
            if (-not $pathByRuleId.ContainsKey($ruleId)) {
                Add-Failure "$(Get-RelativePath $sourceFile.FullName): spec link '$($key.Value)' names no rule"
                continue
            }
            # A clause citation must name a clause the rule actually has, or it
            # silently measures nothing (DOC-RULES-005).
            if ($key.Groups["clause"].Success) {
                $clause = [int] $key.Groups["clause"].Value
                $available = if ($clauseCountByRuleId.ContainsKey($ruleId)) {
                    $clauseCountByRuleId[$ruleId]
                }
                else { 0 }
                if ($clause -lt 1 -or $clause -gt $available) {
                    Add-Failure (
                        "$(Get-RelativePath $sourceFile.FullName): spec link '$($key.Value)' names clause " +
                        "$clause of a rule with $available")
                }
            }
            # What was replaced or dropped keeps its number, and nothing may still rest on it
            # (DOC-AUTHORITY-006(4)).
            if ($terminalStateByKey.ContainsKey($key.Value)) {
                Add-Failure (
                    "$(Get-RelativePath $sourceFile.FullName): spec link '$($key.Value)' names what is " +
                    $terminalStateByKey[$key.Value])
            }
        }
    }
}

# NOT-REQUIRED claims the chapter carries no obligations. A chapter that states
# even one rule cannot make that claim (DOC-GOVERNANCE-001(3)), or the value
# becomes a way to stop counting rules rather than a way to describe an index.
foreach ($entry in $metadataByPath.GetEnumerator()) {
    if ($entry.Value.Fields["conformance"] -ne "NOT-REQUIRED") { continue }
    $stated = $ruleIdsByPath[$entry.Key]
    if ($stated.Count -gt 0) {
        Add-Failure ("{0}: NOT-REQUIRED conformance, but the chapter states {1} rule(s): {2}" -f
            (Get-RelativePath $entry.Key), $stated.Count, ($stated -join ", "))
    }
}

foreach ($entry in $metadataByPath.GetEnumerator()) {
    $path = $entry.Key
    $metadata = $entry.Value
    if (-not $metadata.Fields.ContainsKey("authority") -or
        $metadata.Fields["authority"] -ne "NORMATIVE") {
        continue
    }

    $relativePath = Get-RelativePath $path
    $ruleIds = $ruleIdsByPath[$path]
    if ($ruleIds.Count -eq 0) {
        # A chapter that navigates rather than obliges (DOC-GOVERNANCE-001(3)).
        # It carries no rules, so it has no conformance table and nothing to
        # check below; NOT-REQUIRED is what lets it be NORMATIVE at all.
        if ($metadata.Fields["conformance"] -ne "NOT-REQUIRED") {
            Add-Failure ("${relativePath}: NORMATIVE chapters require at least one stable rule ID, " +
                "or NOT-REQUIRED conformance")
        }
        continue
    }

    $content = Read-Document $path
    $conformanceHeading = [regex]::Match($content, '(?m)^## Conformance\s*$')
    if (-not $conformanceHeading.Success) {
        continue
    }

    $conformanceContent = $content.Substring($conformanceHeading.Index)
    $conformanceRows = @(
        [regex]::Matches(
            $conformanceContent,
            '(?m)^\|\s*(?<rules>[^|\r\n]+?)\s*\|\s*(?<evidence>[^|\r\n]+?)\s*\|\s*(?<level>[^|\r\n]+?)\s*\|\s*$') |
            Where-Object {
                $_.Groups["rules"].Value.Trim() -ne "Rule" -and
                $_.Groups["rules"].Value.Trim() -notmatch "^-+$"
            }
    )

    if ($conformanceRows.Count -eq 0) {
        Add-Failure "${relativePath}: NORMATIVE conformance table has no evidence rows"
        continue
    }

    foreach ($row in $conformanceRows) {
        $evidence = $row.Groups["evidence"].Value.Trim()
        $level = $row.Groups["level"].Value.Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($evidence) -or
            $evidence -match '^(none|tbd|todo|-)$') {
            Add-Failure "${relativePath}: conformance row has unresolved evidence"
        }
        if ($level -in @("reference", "editorial", "optional", "draft", "legacy", "superseded", "withdrawn")) {
            # The clause records that it binds no implementation (DOC-CONFORMANCE-006), or
            # its own state asks for no evidence (DOC-AUTHORITY-006); there is none to level.
            continue
        }
        if ($level -eq "unattributed") {
            # A link naming the rule and no clause. The clauses are separately
            # cited or the table would carry `missing` rows instead, so this
            # does not block a normative chapter — it just measures nothing.
            continue
        }
        if ($level -notin @("structural", "executable", "structural and executable")) {
            Add-Failure "${relativePath}: invalid conformance evidence level '$level'"
        }
    }

    $coveredRules = ($conformanceRows | ForEach-Object {
        $_.Groups["rules"].Value
    }) -join " "
    foreach ($ruleId in $ruleIds) {
        if ($coveredRules -notmatch [regex]::Escape($ruleId)) {
            Add-Failure "${relativePath}: conformance table does not identify rule '$ruleId'"
        }
    }
}

$terminalById = @{}
if (-not (Test-Path -LiteralPath $terminalRegistryPath)) {
    Add-Failure "spec/00-governance/terminal-chapters.json: terminal chapter registry is missing"
}
else {
    try {
        $terminalRegistry = Get-Content -LiteralPath $terminalRegistryPath -Raw |
            ConvertFrom-Json -ErrorAction Stop
        if ($terminalRegistry.version -ne 1) {
            Add-Failure "spec/00-governance/terminal-chapters.json: unsupported registry version '$($terminalRegistry.version)'"
        }

        foreach ($terminal in @($terminalRegistry.chapters)) {
            $requiredTerminalProperties = @(
                "id",
                "version",
                "formerAuthority",
                "state",
                "replaces",
                "replacement"
            )
            $missingTerminalProperty = $false
            foreach ($property in $requiredTerminalProperties) {
                if ($terminal.PSObject.Properties.Name -notcontains $property) {
                    Add-Failure "spec/00-governance/terminal-chapters.json: terminal entry is missing '$property'"
                    $missingTerminalProperty = $true
                }
            }
            if ($missingTerminalProperty) {
                continue
            }

            $terminalId = [string] $terminal.id
            $terminalVersion = [string] $terminal.version
            $formerAuthority = [string] $terminal.formerAuthority
            $terminalState = [string] $terminal.state
            $terminalReplaces = if ($null -eq $terminal.replaces) {
                $null
            }
            else {
                [string] $terminal.replaces
            }
            $replacement = if ($null -eq $terminal.replacement) {
                $null
            }
            else {
                [string] $terminal.replacement
            }

            if ($terminalId -notmatch '^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+$') {
                Add-Failure "spec/00-governance/terminal-chapters.json: invalid terminal chapter id '$terminalId'"
                continue
            }
            if ($terminalById.ContainsKey($terminalId)) {
                Add-Failure "spec/00-governance/terminal-chapters.json: duplicate terminal chapter id '$terminalId'"
                continue
            }
            if ($pathById.ContainsKey($terminalId)) {
                Add-Failure "spec/00-governance/terminal-chapters.json: terminal chapter '$terminalId' is still in the current spec tree"
            }
            if ($terminalVersion -notmatch '^[0-9]+\.[0-9]+$') {
                Add-Failure "spec/00-governance/terminal-chapters.json: '$terminalId' has invalid version '$terminalVersion'"
            }
            if ($formerAuthority -notin $allowedAuthorities) {
                Add-Failure "spec/00-governance/terminal-chapters.json: '$terminalId' has invalid former authority '$formerAuthority'"
            }
            if ($terminalState -notin @("WITHDRAWN", "SUPERSEDED")) {
                Add-Failure "spec/00-governance/terminal-chapters.json: '$terminalId' has invalid terminal state '$terminalState'"
            }
            elseif ($terminalState -eq "SUPERSEDED") {
                if ($formerAuthority -notin @("NORMATIVE", "LEGACY")) {
                    Add-Failure "spec/00-governance/terminal-chapters.json: superseded '$terminalId' must have former NORMATIVE or LEGACY authority"
                }
                if ([string]::IsNullOrWhiteSpace($replacement)) {
                    Add-Failure "spec/00-governance/terminal-chapters.json: superseded '$terminalId' requires a replacement"
                }
            }
            elseif (-not [string]::IsNullOrWhiteSpace($replacement)) {
                Add-Failure "spec/00-governance/terminal-chapters.json: withdrawn '$terminalId' cannot name a replacement"
            }
            if ($terminalState -eq "WITHDRAWN" -and
                -not [string]::IsNullOrWhiteSpace($terminalReplaces)) {
                Add-Failure "spec/00-governance/terminal-chapters.json: withdrawn '$terminalId' cannot join a replacement chain"
            }

            $terminalById[$terminalId] = $terminal
        }
    }
    catch {
        Add-Failure "spec/00-governance/terminal-chapters.json: invalid JSON ($($_.Exception.Message))"
    }
}

$dependenciesById = @{}
foreach ($entry in $metadataByPath.GetEnumerator()) {
    $path = $entry.Key
    $metadata = $entry.Value
    if (-not $metadata.Fields.ContainsKey("id")) {
        continue
    }

    $id = $metadata.Fields["id"]
    $dependencies = @(Get-MetadataList -Metadata $metadata -Name "depends-on" -Path $path)
    $dependenciesById[$id] = $dependencies

    foreach ($dependency in $dependencies) {
        if (-not $pathById.ContainsKey($dependency)) {
            Add-Failure "$(Get-RelativePath $path): dependency '$dependency' does not identify a spec chapter"
            continue
        }

        if ($metadata.Fields.ContainsKey("authority") -and
            $metadata.Fields["authority"] -eq "NORMATIVE") {
            $dependencyPath = $pathById[$dependency]
            $dependencyMetadata = $metadataByPath[$dependencyPath]
            if (-not $dependencyMetadata.Fields.ContainsKey("authority") -or
                $dependencyMetadata.Fields["authority"] -notin @("NORMATIVE", "LEGACY")) {
                Add-Failure "$(Get-RelativePath $path): NORMATIVE chapter depends on non-normative '$dependency'"
            }
        }
    }

    if ($metadata.Fields.ContainsKey("replaces")) {
        $replaces = $metadata.Fields["replaces"]
        if ($replaces -ne "null") {
            if ($replaces -eq $id) {
                Add-Failure "$(Get-RelativePath $path): chapter cannot replace itself"
            }
            elseif ($metadata.Fields.ContainsKey("authority") -and
                $metadata.Fields["authority"] -eq "DRAFT") {
                Add-Failure "$(Get-RelativePath $path): DRAFT chapter cannot activate a replacement relationship"
            }
            elseif ($pathById.ContainsKey($replaces)) {
                $replacedMetadata = $metadataByPath[$pathById[$replaces]]
                if (-not $replacedMetadata.Fields.ContainsKey("authority") -or
                    $replacedMetadata.Fields["authority"] -notin @("NORMATIVE", "LEGACY")) {
                    Add-Failure "$(Get-RelativePath $path): current replacement target '$replaces' is neither NORMATIVE nor LEGACY"
                }
                if ($metadata.Fields.ContainsKey("authority") -and
                    $metadata.Fields["authority"] -eq "NORMATIVE") {
                    Add-Failure "$(Get-RelativePath $path): promoted replacement must move '$replaces' to the terminal registry"
                }
            }
            elseif ($terminalById.ContainsKey($replaces)) {
                $terminal = $terminalById[$replaces]
                if ($metadata.Fields["authority"] -ne "NORMATIVE") {
                    Add-Failure "$(Get-RelativePath $path): only a NORMATIVE replacement may target terminal '$replaces'"
                }
                if ([string] $terminal.state -ne "SUPERSEDED" -or
                    [string] $terminal.formerAuthority -notin @("NORMATIVE", "LEGACY") -or
                    [string] $terminal.replacement -ne $id) {
                    Add-Failure "$(Get-RelativePath $path): terminal replacement record for '$replaces' is inconsistent"
                }
            }
            else {
                Add-Failure "$(Get-RelativePath $path): replacement target '$replaces' is neither current nor terminal"
            }
        }
    }
    elseif ($metadata.Lists.ContainsKey("replaces")) {
        Add-Failure "$(Get-RelativePath $path): 'replaces' must be a chapter ID or null, not a list"
    }

    $seenDependencies = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::Ordinal)
    foreach ($dependency in $dependencies) {
        if (-not $seenDependencies.Add($dependency)) {
            Add-Failure "$(Get-RelativePath $path): duplicate dependency '$dependency'"
        }
    }
}

foreach ($terminalEntry in $terminalById.GetEnumerator()) {
    $terminalId = $terminalEntry.Key
    $terminal = $terminalEntry.Value
    if ([string] $terminal.state -ne "SUPERSEDED") {
        continue
    }

    $replacementId = [string] $terminal.replacement
    if ($pathById.ContainsKey($replacementId)) {
        $replacementMetadata = $metadataByPath[$pathById[$replacementId]]
        if ($replacementMetadata.Fields["authority"] -ne "NORMATIVE" -or
            $replacementMetadata.Fields["replaces"] -ne $terminalId) {
            Add-Failure "spec/00-governance/terminal-chapters.json: current replacement '$replacementId' does not normatively replace '$terminalId'"
        }
    }
    elseif ($terminalById.ContainsKey($replacementId)) {
        $replacementTerminal = $terminalById[$replacementId]
        if ([string] $replacementTerminal.state -ne "SUPERSEDED" -or
            [string] $replacementTerminal.replaces -ne $terminalId) {
            Add-Failure "spec/00-governance/terminal-chapters.json: terminal replacement '$replacementId' does not replace '$terminalId'"
        }
    }
    else {
        Add-Failure "spec/00-governance/terminal-chapters.json: replacement '$replacementId' for '$terminalId' is unknown"
    }

    if ($null -ne $terminal.replaces) {
        $predecessorId = [string] $terminal.replaces
        if (-not $terminalById.ContainsKey($predecessorId)) {
            Add-Failure "spec/00-governance/terminal-chapters.json: predecessor '$predecessorId' for '$terminalId' is not terminal"
        }
        else {
            $predecessor = $terminalById[$predecessorId]
            if ([string] $predecessor.state -ne "SUPERSEDED" -or
                [string] $predecessor.replacement -ne $terminalId) {
                Add-Failure "spec/00-governance/terminal-chapters.json: predecessor '$predecessorId' does not point to '$terminalId'"
            }
        }
    }
}

foreach ($startId in $terminalById.Keys) {
    $terminal = $terminalById[$startId]
    if ([string] $terminal.state -ne "SUPERSEDED") {
        continue
    }

    $visited = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::Ordinal)
    $currentId = $startId
    while ($terminalById.ContainsKey($currentId)) {
        if (-not $visited.Add($currentId)) {
            Add-Failure "spec/00-governance/terminal-chapters.json: replacement cycle reaches '$currentId'"
            break
        }
        $currentId = [string] $terminalById[$currentId].replacement
    }

    if ($pathById.ContainsKey($currentId)) {
        $currentMetadata = $metadataByPath[$pathById[$currentId]]
        if ($currentMetadata.Fields["authority"] -ne "NORMATIVE") {
            Add-Failure "spec/00-governance/terminal-chapters.json: replacement chain from '$startId' ends at non-normative '$currentId'"
        }
    }
    elseif (-not $visited.Contains($currentId)) {
        Add-Failure "spec/00-governance/terminal-chapters.json: replacement chain from '$startId' does not end at a current chapter"
    }
}

foreach ($startId in $dependenciesById.Keys) {
    $pending = [System.Collections.Generic.Queue[string]]::new()
    foreach ($dependency in $dependenciesById[$startId]) {
        $pending.Enqueue($dependency)
    }
    $visited = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::Ordinal)

    while ($pending.Count -gt 0) {
        $currentId = $pending.Dequeue()
        if ($currentId -eq $startId) {
            Add-Failure "$(Get-RelativePath $pathById[$startId]): dependency cycle reaches '$startId'"
            break
        }
        if (-not $visited.Add($currentId)) {
            continue
        }
        if ($dependenciesById.ContainsKey($currentId)) {
            foreach ($dependency in $dependenciesById[$currentId]) {
                $pending.Enqueue($dependency)
            }
        }
    }
}

foreach ($partDirectory in ($specRoots | ForEach-Object { Get-ChildItem -LiteralPath $_ -Directory })) {
    $indexPath = Get-FolderIndex $partDirectory.FullName
    if ($null -eq $indexPath) {
        Add-Failure "$(Get-RelativePath $partDirectory.FullName): part is missing its README"
        continue
    }

    $indexedPaths = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase)
    foreach ($linkPath in Get-LocalLinks $indexPath) {
        [void] $indexedPaths.Add($linkPath)
    }

    foreach ($chapter in Get-DocumentFiles $partDirectory.FullName) {
        if ($chapter.FullName -eq $indexPath) {
            continue
        }

        if (-not $indexedPaths.Contains($chapter.FullName)) {
            Add-Failure "$(Get-RelativePath $chapter.FullName): chapter is not linked from its part index"
        }
    }

    # A part index tabulates each chapter's authority beside its link. That
    # column is a copy, and a copy drifts: promote a chapter and the index goes
    # on calling it APPROVED. A reader who trusts the table and a reader who
    # opens the chapter must reach the same answer (<PART>-INDEX-001).
    $indexLines = (Read-Document $indexPath).Split("`n")
    foreach ($line in $indexLines) {
        if ($line -notmatch '^\|') { continue }
        $linkMatch = [regex]::Match($line, '\[[^\]]*\]\((?<target>[^)#\s]+\.(?:html|md))\)')
        if (-not $linkMatch.Success) { continue }
        $target = [System.IO.Path]::GetFullPath(
            (Join-Path $partDirectory.FullName $linkMatch.Groups["target"].Value))
        if (-not $metadataByPath.ContainsKey($target)) { continue }
        $declared = $metadataByPath[$target].Fields["authority"]
        # Only a cell that is an authority and nothing else: a Purpose column
        # naming DRAFT and NORMATIVE in prose is describing them, not claiming one.
        $values = @($line.Split('|') |
            ForEach-Object { $_.Trim() } |
            Where-Object { $_ -in @("DRAFT", "APPROVED", "NORMATIVE", "LEGACY", "SUPERSEDED", "WITHDRAWN") } |
            Sort-Object -Unique)
        if ($values.Count -eq 0) { continue }
        if ($values.Count -ne 1 -or $values[0] -ne $declared) {
            Add-Failure ("{0}: index records '{1}' for {2}, which declares '{3}'" -f
                (Get-RelativePath $indexPath), ($values -join "/"),
                (Get-RelativePath $target), $declared)
        }
    }
}

foreach ($document in $distributedDocuments) {
    foreach ($linkPath in Get-LocalLinks $document.FullName) {
        if (-not (Test-Path -LiteralPath $linkPath)) {
            Add-Failure "$(Get-RelativePath $document.FullName): broken relative link to '$(Get-RelativePath $linkPath)'"
        }
    }

    $content = Read-Document $document.FullName
    $fenceCount = [regex]::Matches($content, '(?m)^```.*$').Count
    if (($fenceCount % 2) -ne 0) {
        Add-Failure "$(Get-RelativePath $document.FullName): unclosed fenced code block"
    }
}

$historicalFramingPatterns = @(
    "\b(previous|former|old|earlier|legacy)\s+(compiler|implementation|architecture|pipeline|parser|runtime|VM)\b",
    "\bbootstrap(ped|ping)?\s+(compiler|implementation|architecture|pipeline|parser|runtime|VM)\b",
    "\bhistorically\b",
    "\bused to (be|have|parse|compile|emit|support)\b"
)

foreach ($document in $distributedDocuments) {
    if ($document.FullName -eq (Join-Path $specRoot "00-governance\02-documentation-rules.html")) {
        continue
    }

    $content = Read-Document $document.FullName
    foreach ($pattern in $historicalFramingPatterns) {
        if ($content -match $pattern) {
            Add-Failure "$(Get-RelativePath $document.FullName): contains prohibited historical-implementation framing ('$($Matches[0])')"
        }
    }
}

# CONTRACT-HOST-010(5): Caldril.Hosting's major and minor version are the Host ABI's it binds.
$hostHeader = Get-Content -LiteralPath (Join-Path $repositoryRoot "components/caldril-vm/include/caldril/caldril_host.h") -Raw
$hostingProject = Get-Content -LiteralPath (Join-Path $repositoryRoot "components/caldril-vm/hosting/dotnet/Caldril.Hosting/Caldril.Hosting.csproj") -Raw
$abiVersion = (@("MAJOR", "MINOR") | ForEach-Object {
    [regex]::Match($hostHeader, "(?m)^#define RILL_ABI_VERSION_$_ (\d+)u").Groups[1].Value
}) -join "."
$hostingVersion = [regex]::Match($hostingProject, '<VersionPrefix>(\d+\.\d+)\.\d+</VersionPrefix>').Groups[1].Value
if ($abiVersion -notmatch '^\d+\.\d+$' -or $hostingVersion -ne $abiVersion) {
    Add-Failure "Caldril.Hosting.csproj: the package version '$hostingVersion' is not the Host ABI version '$abiVersion' of caldril_host.h (CONTRACT-HOST-010(5))"
}

if ($failures.Count -gt 0) {
    Write-Error ("Documentation checks failed:`n - " + ($failures -join "`n - "))
}

Write-Host "Documentation structure, metadata, links, and authority checks passed ($($chapterDocuments.Count) chapters)."
