[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Gives each pending line of engineering/ids/*.ids the next number in file order, rewrites
# every <prefix>-<ULID> to <prefix>-<number> and renames files named with one.
Invoke-EngScript -Name 'ids.ps1' -Parameters @{ Command = 'finalize' }
