#!/usr/bin/env pwsh
# Provisional ids for parallel work, numbered at merge (engineering/ids/README.html).
#
#   new      -Prefix P -Slug s   mint a ULID, append "pending <ULID> <s>" to engineering/ids/P.ids,
#                                and print the provisional id P-<ULID>
#   finalize                     number every pending line in file order, rewrite every
#                                P-<ULID> in the repository to P-<number>, rename files named
#                                with one, and write the number onto the line
#   check [-Final]               the registries are well formed and every P-<ULID> in the
#                                repository is registered; with -Final, nothing is pending

[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('new', 'finalize', 'check')] [string] $Command,
    [string] $Prefix,
    [string] $Slug,
    [switch] $Final
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'documents.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$idsDir = Join-Path $root 'engineering/ids'

# Crockford base32, as ULIDs use it: no I, L, O or U.
$alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ'
$ulidPattern = '[0-9A-HJKMNP-TV-Z]{26}'
$prefixPattern = '[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*'
$tokenRegex = [regex]"(?<![A-Za-z0-9-])(?<prefix>$prefixPattern)-(?<ulid>$ulidPattern)(?![0-9A-Za-z])"

function New-Ulid {
    $ms = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $chars = [char[]]::new(26)
    for ($i = 9; $i -ge 0; $i--) { $chars[$i] = $alphabet[[int]($ms % 32)]; $ms = [math]::Floor($ms / 32) }
    $bytes = [byte[]]::new(16)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    for ($i = 10; $i -lt 26; $i++) { $chars[$i] = $alphabet[$bytes[$i - 10] % 32] }
    -join $chars
}

# A registry: its header says the number width; each entry is "<number|pending> <ULID> <slug>".
function Read-Registry([string] $path) {
    $lines = @(Get-Content -LiteralPath $path)
    $width = $null
    $entries = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^#\s*width\s+(?<w>\d+)\s*$') { $width = [int]$Matches.w; continue }
        if ($line -match '^\s*(#|$)') { continue }
        if ($line -notmatch "^(?<n>pending|\d+)\s+(?<ulid>$ulidPattern)\s+(?<slug>\S.*)$") {
            throw "$(Split-Path -Leaf $path):$($i + 1): not '<number|pending> <ULID> <slug>': $line"
        }
        $entries.Add([pscustomobject]@{ Line = $i; Number = $Matches.n; Ulid = $Matches.ulid; Slug = $Matches.slug.Trim() })
    }
    if ($null -eq $width) { throw "$(Split-Path -Leaf $path): no '# width N' header" }
    [pscustomobject]@{ Path = $path; Prefix = [IO.Path]::GetFileNameWithoutExtension($path); Width = $width; Lines = $lines; Entries = $entries }
}

function Get-Registries {
    if (-not (Test-Path $idsDir)) { return @() }
    @(Get-ChildItem -LiteralPath $idsDir -Filter '*.ids' | Sort-Object Name | ForEach-Object { Read-Registry $_.FullName })
}

# Tracked and untracked-but-not-ignored text files, outside engineering/ids.
function Get-TextFiles {
    Push-Location $root
    try { $paths = @(git ls-files --cached --others --exclude-standard) } finally { Pop-Location }
    foreach ($relative in ($paths | Sort-Object -Unique)) {
        if ($relative -like 'engineering/ids/*') { continue }
        $full = Join-Path $root $relative
        if (-not [IO.File]::Exists($full)) { continue }
        if ([IO.FileInfo]::new($full).Length -gt 8MB) { continue }
        $bytes = [IO.File]::ReadAllBytes($full)
        if ([Array]::IndexOf($bytes, [byte]0) -ge 0) { continue }
        [pscustomobject]@{ Relative = $relative; Full = $full; Text = [Text.Encoding]::UTF8.GetString($bytes) }
    }
}

# The highest number a prefix already has: a finalized registry line, a spec rule heading
# "### P-NNN —", or a decision record named P-NNNN-*.
function Get-HighestNumber($registry) {
    $high = 0
    foreach ($entry in $registry.Entries) { if ($entry.Number -ne 'pending') { $high = [math]::Max($high, [int]$entry.Number) } }
    $escaped = [regex]::Escape($registry.Prefix)
    $headingRegex = [regex]"(?m)^### $escaped-(?<n>\d+)\s+—"
    $specDocs = @(Get-DocumentFiles (Join-Path $root 'spec')) +
        @(Get-ChildItem -LiteralPath (Join-Path $root 'components') -Directory -ErrorAction SilentlyContinue |
            ForEach-Object { Join-Path $_.FullName 'spec' } | Where-Object { Test-Path -LiteralPath $_ } |
            ForEach-Object { Get-DocumentFiles $_ })
    foreach ($doc in $specDocs) {
        foreach ($m in $headingRegex.Matches((Get-DocumentText $doc.FullName))) { $high = [math]::Max($high, [int]$m.Groups['n'].Value) }
    }
    foreach ($record in Get-ChildItem -LiteralPath (Join-Path $root 'engineering/decisions') -File) {
        if ($record.Name -match "^$escaped-(?<n>\d+)-") { $high = [math]::Max($high, [int]$Matches.n) }
    }
    $high
}

switch ($Command) {
    'new' {
        if ($Prefix -notmatch "^$prefixPattern$") { throw "-Prefix must look like ENG-2026 or VM-FIBER, not '$Prefix'" }
        if ([string]::IsNullOrWhiteSpace($Slug) -or $Slug -match '\s') { throw '-Slug must be one word, e.g. child-heap-quota' }
        New-Item -ItemType Directory -Force -Path $idsDir | Out-Null
        $path = Join-Path $idsDir "$Prefix.ids"
        if (-not (Test-Path -LiteralPath $path)) {
            $width = if ($Prefix -match '^ENG-\d{4}$') { 4 } else { 3 }
            Set-Content -LiteralPath $path -Value @(
                "# $Prefix ids: see README.html. Pending lines are numbered at merge, in file order.",
                "# width $width")
        }
        $ulid = New-Ulid
        Add-Content -LiteralPath $path -Value "pending $ulid $Slug"
        Write-Output "$Prefix-$ulid"
    }

    'finalize' {
        $mapping = @{}
        foreach ($registry in Get-Registries) {
            $pending = @($registry.Entries | Where-Object Number -eq 'pending')
            if ($pending.Count -eq 0) { continue }
            $next = (Get-HighestNumber $registry) + 1
            $lines = [string[]]$registry.Lines
            foreach ($entry in $pending) {
                $number = $next.ToString().PadLeft($registry.Width, '0')
                $mapping["$($registry.Prefix)-$($entry.Ulid)"] = "$($registry.Prefix)-$number"
                $lines[$entry.Line] = "$number $($entry.Ulid) $($entry.Slug)"
                Write-Output "$($registry.Prefix)-$($entry.Ulid) -> $($registry.Prefix)-$number ($($entry.Slug))"
                $next++
            }
            Set-Content -LiteralPath $registry.Path -Value $lines
        }
        if ($mapping.Count -eq 0) { Write-Output 'Nothing pending.'; break }
        $renames = [System.Collections.Generic.List[object]]::new()
        foreach ($file in Get-TextFiles) {
            $text = $tokenRegex.Replace($file.Text, { param($m) if ($mapping.ContainsKey($m.Value)) { $mapping[$m.Value] } else { $m.Value } })
            if ($text -ne $file.Text) { [IO.File]::WriteAllText($file.Full, $text, [Text.UTF8Encoding]::new($false)) }
            $renamed = $tokenRegex.Replace($file.Relative, { param($m) if ($mapping.ContainsKey($m.Value)) { $mapping[$m.Value] } else { $m.Value } })
            if ($renamed -ne $file.Relative) { $renames.Add(@($file.Relative, $renamed)) }
        }
        Push-Location $root
        try {
            foreach ($pair in $renames) {
                git ls-files --error-unmatch -- $pair[0] *> $null
                if ($LASTEXITCODE -eq 0) { git mv -- $pair[0] $pair[1] } else { Move-Item -LiteralPath $pair[0] -Destination $pair[1] }
                Write-Output "renamed $($pair[0]) -> $($pair[1])"
            }
        }
        finally { Pop-Location }
    }

    'check' {
        $failures = [System.Collections.Generic.List[string]]::new()
        $registered = @{}
        foreach ($registry in Get-Registries) {
            $previous = $null
            $sawPending = $false
            foreach ($entry in $registry.Entries) {
                $where = "engineering/ids/$($registry.Prefix).ids:$($entry.Line + 1)"
                if ($registered.ContainsKey($entry.Ulid)) { $failures.Add("${where}: ULID $($entry.Ulid) is also registered as $($registered[$entry.Ulid])") }
                $registered[$entry.Ulid] = "$($registry.Prefix)-$($entry.Ulid)"
                if ($entry.Number -eq 'pending') {
                    $sawPending = $true
                    if ($Final) { $failures.Add("${where}: $($registry.Prefix)-$($entry.Ulid) ($($entry.Slug)) is still pending; run rl run ids.finalize") }
                    continue
                }
                if ($sawPending) { $failures.Add("${where}: a numbered line follows a pending one") }
                if ($entry.Number.Length -ne $registry.Width) { $failures.Add("${where}: $($entry.Number) is not $($registry.Width) digits") }
                if ($null -ne $previous -and [int]$entry.Number -ne $previous + 1) { $failures.Add("${where}: $($entry.Number) does not follow $previous") }
                $previous = [int]$entry.Number
            }
        }
        foreach ($file in Get-TextFiles) {
            foreach ($m in $tokenRegex.Matches($file.Text + "`n" + $file.Relative)) {
                $ulid = $m.Groups['ulid'].Value
                if (-not $registered.ContainsKey($ulid)) { $failures.Add("$($file.Relative): $($m.Value) is not in engineering/ids/$($m.Groups['prefix'].Value).ids") }
                elseif ($registered[$ulid] -ne $m.Value) { $failures.Add("$($file.Relative): $($m.Value) is registered as $($registered[$ulid])") }
                elseif ($Final) { $failures.Add("$($file.Relative): $($m.Value) was never numbered; run rl run ids.finalize") }
            }
        }
        if ($failures.Count -gt 0) {
            $failures | Sort-Object -Unique | ForEach-Object { Write-Host $_ }
            throw "ids.check: $($failures.Count) problem(s)"
        }
        $count = @($registered.Keys).Count
        Write-Output "Provisional ids are consistent ($count registered$(if ($Final) { ', none pending' }))."
    }
}
