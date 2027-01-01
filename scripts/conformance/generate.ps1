[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Rewrites every chapter's conformance table and engineering/conformance-ledger.html
# from the tests' spec: links (eng/generate-conformance.ps1).
Invoke-EngScript -Name 'generate-conformance.ps1'
