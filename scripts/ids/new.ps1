[CmdletBinding()]
param(
    # The id's prefix: a spec rule prefix such as VM-FIBER.
    [Parameter(Mandatory)] [string] $Prefix,

    # One word naming the id, e.g. child-heap-quota.
    [Parameter(Mandatory)] [string] $Slug
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/common.ps1')

# Appends a pending ULID line to engineering/ids/<prefix>.ids and prints <prefix>-<ULID>
# (engineering/ids/README.html).
Invoke-EngScript -Name 'ids.ps1' -Parameters @{ Command = 'new'; Prefix = $Prefix; Slug = $Slug }
