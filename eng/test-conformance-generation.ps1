[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'documents.ps1')
$source = Join-Path $PSScriptRoot 'generate-conformance.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Generator must parse.' }
foreach ($name in @('Get-RelativePath', 'Read-TestCitations', 'Format-EvidenceRow', 'New-PermanentId', 'Format-HtmlSection', 'Get-UnevidencedKind', 'New-UnevidencedRow', 'Get-ConformanceRows')) {
    $function = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name }, $true)
    Invoke-Expression $function.Extent.Text
}
$generatedMarker = '<!-- Generated -->'
$repositoryRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('conformance-' + [guid]::NewGuid())
try {
    New-Item -ItemType Directory -Path "$repositoryRoot/tests", "$repositoryRoot/examples" | Out-Null
    @'
public sealed class EvidenceTests
{
    // spec: TEST-EVIDENCE-001(1)
    [Fact]
    public async Task RunsViaSharedCompilerHelper()
    {
        await CompilerExecutionTests.CompileAndRunWithStandardLibraryAsync("fixture", "source");
    }
    // spec: TEST-EVIDENCE-002(1)
    [Fact]
    public void ChecksStructure()
    {
        Assert.Equal(1, layout.Count);
    }
    // spec: TEST-EVIDENCE-009(1)
    [Fact]
    public void ExpressionOnly() => Assert.Equal(1, layout.Count);
    // spec: TEST-EVIDENCE-010(1)
    [Fact]
    public Task ExpressionRunner() => CompilerExecutionTests.CompileAndRunAsync("fixture", "source");
    // spec: TEST-EVIDENCE-011(1)
    [Fact]
    public Task RawSourceRunner() => CompilerExecutionTests.CompileAndRunAsync("fixture", """
        // spec: TEST-EVIDENCE-012(1)
        public void FakeEmbeddedDeclaration() { }
        """);
    // spec: TEST-EVIDENCE-013(1)
    [Fact]
    public async Task CompilationRejectionIsStructural()
    {
        var (compilation, _) = await CompilerExecutionTests.CompileAndRunProjectWithStandardLibraryAsync("fixture");
        Assert.False(compilation.Succeeded);
    }
    // spec: TEST-EVIDENCE-003(1)
    [Fact(
        Skip = "not implemented")]
    public void SkippedWitness()
    {
        VmRunner.Run();
    }
    // spec: TEST-EVIDENCE-004(1)
    [Fact(Skip = null)]
    public void EnabledNullSkip()
    {
        Assert.Equal(1, layout.Count);
    }
}
'@ | Set-Content "$repositoryRoot/tests/evidence.cs"
    @'
// spec: TEST-EVIDENCE-005(1)
TEST_CASE("skipped" * doctest::skip()) {
  executeVm();
}
// spec: TEST-EVIDENCE-006(1)
TEST_CASE("multiline skipped"
          * doctest::skip(true)) {
  executeVm();
}
// spec: TEST-EVIDENCE-007(1)
TEST_CASE("enabled" * doctest::skip(false)) {
  executeVm();
}
// spec: TEST-EVIDENCE-008(1)
TEST_CASE("layout only") {
  CHECK(layout.size() == 1);
}
'@ | Set-Content "$repositoryRoot/tests/evidence.cpp"
    $citations = Read-TestCitations
    foreach ($key in @('003','005','006','012')) {
        if ($citations.ContainsKey("TEST-EVIDENCE-$key(1)")) { throw "Skipped $key was cited." }
    }
    foreach ($key in @('001','007','010','011')) {
        if (-not $citations["TEST-EVIDENCE-$key(1)"][0].Executable) { throw "$key must be executable." }
    }
    foreach ($key in @('002','004','008','009','013')) {
        if ($citations["TEST-EVIDENCE-$key(1)"][0].Executable) { throw "$key must be structural." }
    }
    $mixed = Format-EvidenceRow -Tests @($citations['TEST-EVIDENCE-001(1)'][0], $citations['TEST-EVIDENCE-002(1)'][0])
    if ($mixed.Level -ne 'structural and executable') { throw 'Mixed evidence lost an observation kind.' }

    # Ids in the stored format are permanent: a rewritten section keeps its own and its rows',
    # a new row gets a new one, and a run with nothing new writes the same text.
    $rows = @([pscustomobject]@{ Rule = 'TEST-EVIDENCE-001(1)'; Evidence = '`a<b> & c`, `d`'; Level = 'structural' })
    $first = Format-HtmlSection -Rows $rows -Existing ''
    if ($first -notmatch '<td><code>a&lt;b&gt; &amp; c</code>, <code>d</code></td>') { throw 'Evidence must be escaped.' }
    if ((Format-HtmlSection -Rows $rows -Existing $first) -cne $first) { throw 'An unchanged section must be written as it was.' }
    $rows[0].Level = 'executable'
    $rows = @([pscustomobject]@{ Rule = 'TEST-EVIDENCE-000'; Evidence = '`e`'; Level = 'structural' }) + $rows
    $second = Format-HtmlSection -Rows $rows -Existing $first
    $firstIds = @([regex]::Matches($first, ' id="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    $secondIds = @([regex]::Matches($second, ' id="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    if ($secondIds[0] -cne $firstIds[0] -or $secondIds[2] -cne $firstIds[1]) { throw 'A section and its rows must keep their ids.' }
    foreach ($id in $secondIds) {
        if ($id -cnotmatch '^(?=.*[0-9])(?=.*[A-Z])[0-9A-HJKMNP-TV-Z]{10}$') { throw "'$id' is not a permanent id." }
    }
    # DOC-AUTHORITY-006, -007: what a title or clause declares, and what it then asks for.
    foreach ($case in @(
            @('lookup {draft}', 'DRAFT', $false), @('lookup {legacy: now see VM-LOAD-020}', 'LEGACY', $false),
            @('lookup {legacy, optional}', 'LEGACY', $true), @('lookup {optional}', $null, $true),
            @('Draft: a proposal.', 'DRAFT', $false), @('Legacy optional: a form.', 'LEGACY', $true),
            @('Optional: latitude.', $null, $true), @('an object `{draft}`', $null, $false),
            @('drafts: a list.', $null, $false))) {
        $declared = Get-AuthorityDeclaration $case[0]
        if ($declared.State -ne $case[1] -or $declared.Optional -ne $case[2] -or $declared.Invalid) {
            throw "'$($case[0])' was read as '$($declared.State)', optional $($declared.Optional), invalid '$($declared.Invalid)'."
        }
    }
    if (-not (Get-AuthorityDeclaration 'lookup {legcy}').Invalid) { throw 'An unknown state must be reported.' }
    $clauses = Get-ClauseTexts "`n`n1. one`n   more {draft}`n2. two`n`n   - {legacy}`n`nafter {withdrawn}`n"
    if ($clauses.Count -ne 2 -or (Get-AuthorityDeclaration $clauses[1]).State -ne 'DRAFT' -or
        (Get-AuthorityDeclaration $clauses[2]).State -ne 'LEGACY') { throw 'A clause must be read with its own text only.' }
    # state, optional, cited, implemented, the kind that needs no test
    foreach ($case in @(
            @('NORMATIVE', $false, $false, $false, $null), @('NORMATIVE', $true, $false, $false, 'Optional'),
            @('NORMATIVE', $true, $false, $true, $null), @('APPROVED', $true, $true, $true, $null),
            @('LEGACY', $false, $false, $true, 'LEGACY'), @('LEGACY', $false, $true, $true, $null),
            @('DRAFT', $true, $false, $true, 'DRAFT'), @('WITHDRAWN', $false, $true, $true, 'WITHDRAWN'))) {
        $kind = Get-UnevidencedKind -State $case[0] -Optional $case[1] -Cited $case[2] -Implemented $case[3]
        if ($kind -ne $case[4]) { throw "$($case -join ', ') gave '$kind'." }
    }
    $levels = @(Get-ConformanceRows -RuleIds @('A-B-001', 'A-B-002') -Citations @{} -Implementations @{} `
            -ClauseCounts @{ 'A-B-001' = 2; 'A-B-002' = 0 } `
            -ClauseKinds @{ 'A-B-001(2)' = 'Legacy'; 'A-B-002' = 'Optional' } | ForEach-Object { $_.Level })
    if (($levels -join ' ') -ne 'missing legacy optional') { throw "Rows came as '$($levels -join ' ')'." }
    Write-Host 'Conformance generator: 38 checks passed (skip decorators, xunit Skip, executable, structural, mixed, stored section, authority states).'
}
finally { Remove-Item -Recurse -Force $repositoryRoot }
