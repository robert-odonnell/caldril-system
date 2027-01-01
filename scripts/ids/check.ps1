[CmdletBinding()]
param(
    # Also fail while any id is pending, as after a merge.
    [switch] $Final
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Fails when a register in engineering/ids is malformed or not consecutive, or a
# <prefix>-<ULID> in the repository is not registered (engineering/ids/README.html).
Invoke-EngScript -Name 'ids.ps1' -Parameters @{ Command = 'check'; Final = [bool]$Final }
