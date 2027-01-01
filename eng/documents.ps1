# Reads this repository's documents for the scripts that check or generate them.
#
# A document is stored as HTML in the strict subset kn writes (fragments/1): well-formed apart
# from `meta`, `hr` and `br`. A component that keeps its specification in Markdown is read as it
# is. Get-DocumentText gives both as the same Markdown text, so a check states its rule once.
# Dot-source this file.

$documentMarker = '<meta name="kn-format" content="fragments/1">'

# The documents under a folder: the stored HTML ones and any Markdown ones.
function Get-DocumentFiles {
    param([Parameter(Mandatory)][string] $Folder)

    Get-ChildItem -LiteralPath $Folder -Recurse -File |
        Where-Object {
            $_.Extension -eq '.md' -or
            ($_.Extension -eq '.html' -and
                (Get-Content -LiteralPath $_.FullName -TotalCount 5) -contains $documentMarker)
        }
}

# The file that is a folder's own text, or nothing.
function Get-FolderIndex {
    param([Parameter(Mandatory)][string] $Folder)

    foreach ($name in @('README.html', 'README.md')) {
        $path = Join-Path $Folder $name
        if (Test-Path -LiteralPath $path) { return $path }
    }
}

function ConvertTo-HtmlText {
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Text)

    $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

# Text whose only markup is `code`, as the stored format writes it.
function ConvertTo-InlineHtml {
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Text)

    [regex]::Replace((ConvertTo-HtmlText $Text), '`([^`]+)`', '<code>$1</code>')
}

function Get-DocumentText {
    param([Parameter(Mandatory)][string] $Path)

    $raw = [System.IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
    if ([System.IO.Path]::GetExtension($Path) -ne '.html') { return $raw }

    $body = $raw -replace '^\s*<!DOCTYPE html>', ''
    $body = [regex]::Replace($body, '<(meta|hr|br)\b([^>]*?)/?>', '<$1$2/>')
    $xml = [System.Xml.XmlDocument]::new()
    $xml.PreserveWhitespace = $true
    # A document that is not well formed throws here, with its line.
    $xml.LoadXml("<document>$body</document>")
    $article = $xml.DocumentElement.SelectSingleNode('article')
    if ($null -eq $article) { throw 'the document has no article' }

    $out = [System.Text.StringBuilder]::new()
    Write-DocumentBlocks $article $out ''
    return $out.ToString()
}

function Get-InlineText {
    param([Parameter(Mandatory)][System.Xml.XmlNode] $Node)

    -join @($Node.ChildNodes | ForEach-Object { Get-InlineNodeText $_ })
}

function Get-InlineNodeText {
    param([Parameter(Mandatory)][System.Xml.XmlNode] $Node)

    switch ($Node.Name) {
        '#comment' { '' }
        'br' { "`n" }
        'code' { '`' + $Node.InnerText + '`' }
        'strong' { '**' + (Get-InlineText $Node) + '**' }
        'em' { '*' + (Get-InlineText $Node) + '*' }
        'a' { '[' + (Get-InlineText $Node) + '](' + $Node.GetAttribute('href') + ')' }
        default { $Node.HasChildNodes ? (Get-InlineText $Node) : $Node.Value }
    }
}

function Write-DocumentBlocks {
    param([System.Xml.XmlNode] $Node, [System.Text.StringBuilder] $Out, [string] $Indent)

    $blocks = @('p', 'pre', 'blockquote', 'details', 'summary', 'hr', 'ul', 'ol', 'table', 'section',
        'h1', 'h2', 'h3', 'h4', 'h5', 'h6')
    $inline = ''
    foreach ($child in $Node.ChildNodes) {
        $name = $child.Name
        if ($name -eq '#comment') {
            [void] $Out.Append("$Indent$($child.OuterXml)`n`n")
            continue
        }
        if ($name -notin $blocks) {
            $inline += Get-InlineNodeText $child
            continue
        }
        if ($inline.Trim()) { Write-DocumentParagraph $inline $Out $Indent }
        $inline = ''

        switch -Regex ($name) {
            '^h[1-6]$' {
                [void] $Out.Append(('#' * [int] $name.Substring(1)) + " $(Get-InlineText $child)`n`n")
            }
            '^(p|summary)$' { Write-DocumentParagraph (Get-InlineText $child) $Out $Indent }
            '^(section|details|blockquote)$' { Write-DocumentBlocks $child $Out $Indent }
            '^hr$' { [void] $Out.Append("$Indent---`n`n") }
            '^pre$' {
                $code = $child.SelectSingleNode('code')
                $language = $null -eq $code ? '' : $code.GetAttribute('data-lang')
                $text = $child.InnerText.Replace("`n", "`n$Indent")
                [void] $Out.Append("$Indent``````$language`n$Indent$text`n$Indent```````n`n")
            }
            '^(ul|ol)$' {
                $number = $child.GetAttribute('start') ? [int] $child.GetAttribute('start') : 1
                foreach ($item in $child.SelectNodes('li')) {
                    $marker = $name -eq 'ol' ? "$number. " : '- '
                    $inner = $Indent + (' ' * $marker.Length)
                    $text = [System.Text.StringBuilder]::new()
                    Write-DocumentBlocks $item $text $inner
                    [void] $Out.Append("$Indent$marker" + $text.ToString().Trim() + "`n")
                    $number++
                }
                [void] $Out.Append("`n")
            }
            '^table$' {
                if ($child.GetAttribute('data-kind') -eq 'front-matter') { Write-FrontMatter $child $Out }
                else { Write-DocumentTable $child $Out $Indent }
            }
        }
    }
    if ($inline.Trim()) { Write-DocumentParagraph $inline $Out $Indent }
}

function Write-DocumentParagraph {
    param([string] $Text, [System.Text.StringBuilder] $Out, [string] $Indent)

    [void] $Out.Append($Indent + $Text.Trim().Replace("`n", "`n$Indent") + "`n`n")
}

function Write-DocumentTable {
    param([System.Xml.XmlNode] $Table, [System.Text.StringBuilder] $Out, [string] $Indent)

    foreach ($row in $Table.SelectNodes('.//tr')) {
        $cells = @(foreach ($cell in $row.SelectNodes('th|td')) {
                (Get-InlineText $cell).Trim().Replace("`n", ' ').Replace('|', '\|')
            })
        [void] $Out.Append("$Indent| $($cells -join ' | ') |`n")
        if ($row.ParentNode.Name -eq 'thead') {
            [void] $Out.Append("$Indent|" + ('---|' * $cells.Count) + "`n")
        }
    }
    [void] $Out.Append("`n")
}

# Front matter goes back to the head of the text, where Markdown keeps it.
function Write-FrontMatter {
    param([System.Xml.XmlNode] $Table, [System.Text.StringBuilder] $Out)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('---')
    $article = $Table.SelectSingleNode('ancestor::article')
    if ($null -eq $Table.SelectSingleNode('tr[th="id"]')) { $lines.Add("id: $($article.GetAttribute('id'))") }
    foreach ($row in $Table.SelectNodes('.//tr')) {
        $key = $row.SelectSingleNode('th').InnerText.Trim()
        $value = $row.SelectSingleNode('td')
        $items = @($value.SelectNodes('ul/li') | ForEach-Object { $_.InnerText.Trim() })
        if ($items.Count -gt 0) {
            $lines.Add("${key}:")
            foreach ($item in $items) { $lines.Add("  - $item") }
        }
        elseif ($value.InnerText.Trim()) { $lines.Add("${key}: $($value.InnerText.Trim())") }
        # An empty cell is a field with no value: no list items, or nothing replaced.
        elseif ($key -eq 'replaces') { $lines.Add("${key}: null") }
        elseif ($key -eq 'depends-on') { $lines.Add("${key}: []") }
        else { $lines.Add("${key}: `"`"") }
    }
    $lines.Add('---')
    [void] $Out.Insert(0, ($lines -join "`n") + "`n`n")
}

# What a rule's title or a clause declares about its own authority (DOC-AUTHORITY-006, -007):
# State, or nothing where it inherits; Optional; and Invalid, the text of a trailing brace that
# declares neither.
function Get-AuthorityDeclaration {
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Text)

    $state = 'draft|approved|normative|legacy|superseded|withdrawn'
    $declaration = "(?:(?<state>$state)(?:,? +(?<optional>optional))?|(?<optional>optional))"
    $trimmed = $Text.Trim()
    $brace = [regex]::Match($trimmed, '(?<!`)\{(?<text>[^{}]*)\}$')
    $match = if ($brace.Success) {
        [regex]::Match($brace.Groups['text'].Value.Trim(), "(?is)^$declaration(?::.*)?$")
    }
    else { [regex]::Match($trimmed, "^(?=[A-Z])(?i:$declaration): ") }
    return @{
        State = $match.Groups['state'].Success ? $match.Groups['state'].Value.ToUpperInvariant() : $null
        Optional = $match.Groups['optional'].Success
        Invalid = $brace.Success -and -not $match.Success ? $brace.Value : $null
    }
}

# A rule's clauses, by number: its top-level numbered items with their indented text.
function Get-ClauseTexts {
    param([Parameter(Mandatory)][AllowEmptyString()][string] $RuleBody)

    $texts = @{}
    foreach ($clause in [regex]::Matches(
            $RuleBody, '(?m)^(?<number>\d+)\. (?<text>.*(?:\n(?:[ \t]*\n)*[ \t]+\S.*)*)')) {
        $texts[[int] $clause.Groups['number'].Value] = $clause.Groups['text'].Value
    }
    return $texts
}
