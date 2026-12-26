# Runs as the disposable standard user, from the unpacked directory.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location $PSScriptRoot
$user = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if ($user.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'The test needs a standard user'
}
Write-Output "Standard user, package at $PSScriptRoot"
$env:Path = "$env:SystemRoot\System32;$env:SystemRoot"
foreach ($name in 'ERL_LIBS','ERL_ROOTDIR','ERLANG_HOME','MIX_ENV','PGROOT','PGDATA','PGHOST','PGUSER','PGBIN') {
    Remove-Item "Env:$name" -ErrorAction SilentlyContinue
}
if (Get-Command erl,elixir,mix,psql,python -ErrorAction SilentlyContinue) {
    throw 'Unexpected external runtime on PATH'
}
& ./python/python.exe -I tools/extract/extract_all.py --help | Out-Null
& ./python/python.exe -I tools/extract/test_extract_all.py
& ./python/python.exe -I -c "import sys; sys.path.insert(0, 'tools/terrain'); import extract_terrain as t; t.map_names = lambda: {i:'Example' for i in t.event_worlds()}; assert t.maps_with_spawns() == ['Example']"
# initdb places the absolute share path in a UTF-8 bootstrap script using
# the Windows code page. Give it an ASCII alias in this logon session only.
$used = [Environment]::GetLogicalDrives()
$drive = @(90..68 | ForEach-Object { "$([char]$_):" } | Where-Object { "$_\" -notin $used })[0]
if (-not $drive) { throw 'No free letter for the private database' }
subst.exe $drive $PSScriptRoot
Set-Location "$drive\"
$pg = "$drive/pgsql/bin"
& "$pg/pg_ctl.exe" --version
$env:PROOF_PASSWORD = [guid]::NewGuid().ToString('N').Substring(0, 16)
$env:PGPASSWORD = [guid]::NewGuid().ToString('N')
$env:PGPORT = '55436'
$env:PGUSER = 'dred'
$env:PGHOST = '127.0.0.1'
$env:PGDATABASE = 'postgres'
$env:DATABASE_URL = "postgres://dred:$($env:PGPASSWORD)@127.0.0.1:55436/postgres"
# Without client tables the open zones report every absent creature template.
# Keep output bounded so the login and shutdown diagnostics survive.
$env:LOG_LEVEL = 'error'
$env:PHX_SERVER = 'true'
$env:RELEASE_DISTRIBUTION = 'none'
$env:SECRET_KEY_BASE = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(64))
$env:CLOAK_KEY = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
$env:RESEND_API_KEY = 'offline-proof-no-mail'
foreach ($name in 'WORLD_PUBLIC_ADDRESS','AUTH_HOST','REALM_HOST','WORLD_HOST','PHX_HOST','PHX_IP','API_IP') {
    Set-Item "Env:$name" '127.0.0.1'
}
Set-Content pw.txt $env:PGPASSWORD -Encoding ascii
try {
    Write-Output "Initializing PostgreSQL from $drive"
    & "$pg/initdb.exe" -D world -U dred --auth=scram-sha-256 --pwfile=pw.txt --locale=C -E UTF8
} finally {
    Remove-Item pw.txt
}
function Test-Boot {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Write-Output "Starting release, boot $env:PROOF_BOOT"
    $env:OPENSSL_MODULES = "$drive\openssl"
    $path = $env:Path
    $env:Path = "$env:OPENSSL_MODULES;$path"
    $process = Start-Process $env:ComSpec -ArgumentList '/d /c server\bin\bezgelor.bat eval "Code.eval_file(hd(System.argv()))" probe.exs' `
        -PassThru -NoNewWindow -RedirectStandardOutput server.log -RedirectStandardError error.log
    $env:Path = $path
    Remove-Item Env:OPENSSL_MODULES
    try {
        while (-not (Test-Path ready)) {
            if ($process.HasExited -or $clock.Elapsed.TotalSeconds -gt 110) {
                throw "Release failed before readiness, exit code $($process.ExitCode)"
            }
            Start-Sleep -Seconds 1
        }
        Write-Output "Checking service listeners"
        $beam = [int](Get-Content ready)
        $db = [int](Get-Content world/postmaster.pid -First 1)
        $listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
        foreach ($port in 6600,23115,24000,4000,4002,55436) {
            $bound = @($listeners | Where-Object Port -eq $port)
            if ($bound.Count -ne 1 -or $bound[0].Address.ToString() -ne '127.0.0.1') {
                throw "Expected only loopback for $port"
            }
        }
        $sockets = netstat.exe -ano -p tcp | Select-String "LISTENING\s+($beam|$db)\s*$"
        if (-not $sockets -or ($sockets | Where-Object { $_.Line -notmatch '^\s*TCP\s+127\.0\.0\.1:' })) {
            throw 'Unexpected database or server listener'
        }
        do {
            $health = Invoke-RestMethod http://127.0.0.1:4002/health -TimeoutSec 15
            if ($health.status -ne 'starting') { break }
            Start-Sleep -Seconds 1
        } while ($clock.Elapsed.TotalSeconds -lt 90)
        if ($health.status -eq 'starting') { throw 'Warmup did not finish' }
        if ($health.database.status -ne 'up') { throw 'Database unavailable' }
        Write-Output "Health $($health.status), all six listeners on loopback, ready in $($clock.Elapsed.TotalSeconds)s"
        Select-String -Path server.log -Pattern 'Verified account' | ForEach-Object { $_.Line }
        & ./python/python.exe -I login.py
        Write-Output 'Stopping release'
        Set-Content shutdown 'stop'
        if (-not $process.WaitForExit(60000) -or $process.ExitCode -ne 0) { throw 'Shutdown failed' }
        Remove-Item ready,shutdown
    } catch {
        Get-Content server.log,error.log | Select-String '^(\*\*|Local health|Verified account)|\[error\]|\.exs?:[0-9]' | Select-Object -Last 12 | ForEach-Object { $_.Replace($env:PGPASSWORD, '[redacted]').Replace($env:PROOF_PASSWORD, '[redacted]') }
        throw
    }
}
function Invoke-Sql($Query) {
    & "$pg/psql.exe" -X -v ON_ERROR_STOP=1 -Atc $Query
}
foreach ($boot in 1,2) {
    # A captured native pipeline waits for EOF on handles inherited by the
    # database daemon. Wait for pg_ctl itself, leaving the server running.
    $ctl = Start-Process "$pg/pg_ctl.exe" -NoNewWindow -PassThru -ArgumentList `
        '-D world -l pg.log -o "-h 127.0.0.1 -p 55436" -w start'
    if (-not $ctl.WaitForExit(60000) -or $ctl.ExitCode -ne 0) {
        Get-Content pg.log -Tail 10
        throw 'PostgreSQL startup failed'
    }
    try {
        $env:PROOF_BOOT = "$boot"
        Test-Boot
        if ((Invoke-Sql "SELECT count(*) FROM realms") -ne '1' -or
            (Invoke-Sql "SELECT address FROM realms") -ne '127.0.0.1') { throw 'Wrong realm list' }
        if ($boot -eq 1) {
            Write-Output 'Saving backup'
            & "$pg/pg_dump.exe" -Fc -f backup.dump
        } else {
            if ((Invoke-Sql "SELECT name FROM characters") -ne 'TestHero') { throw 'Restart lost the character' }
            Invoke-Sql 'CREATE DATABASE restored'
            Write-Output 'Restoring backup'
            & "$pg/pg_restore.exe" --exit-on-error -d restored backup.dump
            if ((& "$pg/psql.exe" -X -d restored -Atc "SELECT name FROM characters") -ne 'TestHero') {
                throw 'Restore lost the character'
            }
        }
    } finally {
        & "$pg/pg_ctl.exe" -D world -m fast -w stop
    }
}
Set-Location $PSScriptRoot
subst.exe $drive /D
Write-Output 'PASS Windows release, restart and restore'
try {
    & ./dred.exe
} finally {
    if (Test-Path local-server/runtime/failure.txt) { Get-Content local-server/runtime/failure.txt }
}
