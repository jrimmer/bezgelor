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
    Copy-Item "dred/app/target/debug/examples/dred.exe","$env:RUNNER_TEMP/fixture.exe","$env:RUNNER_TEMP/new-fixture.exe","$env:RUNNER_TEMP/bezgelor-local.exe" $root
    $credential = [pscredential]::new("$env:COMPUTERNAME\$name", $pw)
    $run = Start-Process "$PSHOME/pwsh.exe" -Credential $credential -WorkingDirectory $root -LoadUserProfile `
        -ArgumentList '-NoProfile -NonInteractive -Command "try { ./smoke.ps1 *> transcript.txt } catch { $_ | Out-String >> transcript.txt; exit 1 }"' `
        -PassThru
    $done = $run.WaitForExit(780000)
    Get-Content "$root/transcript.txt" -Tail 100
    if (-not $done) {
        Get-Process -IncludeUserName | Where-Object UserName -like "*\$name" | Format-Table Id,ProcessName,CPU
        foreach ($log in 'pg.log','server.log','error.log') {
            if (Test-Path "$root/$log") {
                Get-Content "$root/$log" -Tail 12 | ForEach-Object { $_ -replace '[A-Za-z0-9+/]{30,}={0,2}', '[redacted]' }
            }
        }
        throw 'Timed out running the Windows proof'
    }
    if ($run.ExitCode -ne 0 -or -not (Select-String 'PASS signed DRED install' "$root/transcript.txt" -Quiet)) {
        throw 'The standard user could not run the portable server'
    }
} finally {
    Remove-LocalUser -Name $name
}
