# Only for a clean CI checkout. No client files or generated player data belong in this bundle.
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = (New-Item -Type Directory -Path $Stage).FullName
$release = '_build/prod/rel/bezgelor'
& "$PSScriptRoot/check-release.ps1" $release
Copy-Item -Recurse $release "$root/server"

function Get-CheckedZip($Url, $Digest, $Name) {
    $zip = Join-Path $env:RUNNER_TEMP $Name
    curl.exe --proto '=https' -fsSL --retry 3 -o $zip $Url
    if ((Get-FileHash -Algorithm SHA256 $zip).Hash -ne $Digest) {
        throw "Unexpected digest for $Name"
    }
    return $zip
}

$pg = Get-CheckedZip 'https://get.enterprisedb.com/postgresql/postgresql-16.16-4-windows-x64-binaries.zip' `
    '0e826c1a89861d42ebd2cbbb39a98a6ee500e5a4777851b28649351813a9dd96' 'pg16.zip'
7z x $pg "-o$root" 'pgsql/bin/*' 'pgsql/lib/*' 'pgsql/share/*' 'pgsql/doc/*COPYRIGHT*' -y
$py = Get-CheckedZip 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip' `
    '4acbed6dd1c744b0376e3b1cf57ce906f9dc9e95e68824584c8099a63025a3c3' 'python.zip'
7z x $py "-o$root/python" -y
foreach ($dir in 'archive','terrain','tbl_extractor','extract') {
    $dest = New-Item -Type Directory -Path "$root/tools/$dir"
    Copy-Item "tools/$dir/*.py" $dest.FullName
}
Copy-Item -Recurse tools/botkit/bezgelor_botkit "$root/tools"
Copy-Item tools/botkit/LICENSE "$root/tools/bezgelor_botkit"
Copy-Item "$PSScriptRoot/login.py" $root
Copy-Item LICENSE,NOTICE $root
Copy-Item "$PSScriptRoot/probe.exs","$PSScriptRoot/smoke.ps1" $root
Push-Location $root
try {
    7z a -tzip -mx=1 "$env:RUNNER_TEMP/proof.zip" .\*
} finally {
    Pop-Location
}
Get-FileHash "$env:RUNNER_TEMP/proof.zip" | Format-List
