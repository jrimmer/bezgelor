param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
foreach ($part in 'bin/bezgelor.bat','erts-*/bin/erl.exe','lib/bezgelor_portal-*/priv/static/cache_manifest.json') {
    if (-not (Test-Path (Join-Path $Root $part) -PathType Leaf)) {
        throw "Incomplete Windows release, missing $part"
    }
}
