# Only on a disposable Windows runner. The temporary user owns no machine services.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows') {
    throw 'Run this proof in Windows CI'
}
$root = "C:\DRED proof $([char]0xE9)"
$name = 'DredProof'
$pw = ConvertTo-SecureString ("Z0!" + [guid]::NewGuid().ToString('N')) -AsPlainText -Force
New-LocalUser -Name $name -Password $pw -AccountNeverExpires
try {
    $sid = (Get-LocalUser -Name $name).SID
    Add-LocalGroupMember -SID 'S-1-5-32-545' -Member $name
    New-Item -Type Directory -Path $root | Out-Null
    icacls.exe $root /grant "*${sid}:(OI)(CI)M"
    7z x "$env:RUNNER_TEMP/proof.zip" "-o$root" -y
    $credential = [pscredential]::new("$env:COMPUTERNAME\$name", $pw)
    $run = Start-Process "$PSHOME/pwsh.exe" -Credential $credential -WorkingDirectory $root -LoadUserProfile `
        -ArgumentList '-NoProfile -NonInteractive -Command "try { ./smoke.ps1 *> transcript.txt } catch { $_ | Out-String >> transcript.txt; exit 1 }"' `
        -PassThru -Wait
    Get-Content "$root/transcript.txt" -Tail 100
    if ($run.ExitCode -ne 0 -or -not (Select-String 'PASS Windows release' "$root/transcript.txt" -Quiet)) {
        throw 'The standard user could not run the portable server'
    }
} finally {
    Remove-LocalUser -Name $name
}
