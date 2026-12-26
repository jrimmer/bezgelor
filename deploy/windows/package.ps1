# Package a clean staging tree with the Rust controller. The caller signs the
# entire output file in the DRED distribution manifest, including the archive.
param([Parameter(Mandatory)][string]$Stage, [Parameter(Mandatory)][string]$OutputFile)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$zip = "$OutputFile.zip"
if ((Test-Path $zip) -or (Test-Path $OutputFile)) { throw 'Use a fresh package destination' }
Push-Location $Stage
try {
    7z a -tzip -mx=1 $zip .\* | Out-Null
} finally {
    Pop-Location
}
Copy-Item 'tools/bezgelor-local/target/release/bezgelor-local.exe' $OutputFile
$stream = [IO.File]::OpenWrite($OutputFile)
try {
    $stream.Position = $stream.Length
    $payload = [IO.File]::OpenRead($zip)
    try {
        $payload.CopyTo($stream)
        $stream.Write([BitConverter]::GetBytes([long]$payload.Length))
    } finally { $payload.Dispose() }
    if ($stream.Length -gt 256MB) { throw 'Package exceeds DRED download limit' }
    Write-Output "Packaged $($stream.Length) bytes"
} finally {
    $stream.Dispose()
    Remove-Item $zip
}
