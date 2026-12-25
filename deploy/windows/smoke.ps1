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
$pg = "$PSScriptRoot/pgsql/bin"
& "$pg/pg_ctl.exe" --version
$env:PGPASSWORD = [guid]::NewGuid().ToString('N')
$env:PGPORT = '55436'
$env:PGUSER = 'dred'
$env:PGHOST = '127.0.0.1'
$env:PGDATABASE = 'postgres'
$env:DATABASE_URL = "postgres://dred:$($env:PGPASSWORD)@127.0.0.1:55436/postgres"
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
    & "$pg/initdb.exe" -D world -U dred --auth=scram-sha-256 --pwfile=pw.txt --locale=C -E UTF8
} finally {
    Remove-Item pw.txt
}
function Test-Boot {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $process = Start-Process $env:ComSpec -ArgumentList '/d /c server\bin\bezgelor.bat eval "Code.eval_file(hd(System.argv()))" probe.exs' `
        -PassThru -NoNewWindow -RedirectStandardOutput server.log -RedirectStandardError error.log
    try {
        while (-not (Test-Path ready)) {
            if ($process.HasExited -or $clock.Elapsed.TotalMinutes -gt 4) {
                throw "Release failed before readiness, exit code $($process.ExitCode)"
            }
            Start-Sleep -Seconds 1
        }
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
        $health = Invoke-RestMethod http://127.0.0.1:4002/health -TimeoutSec 15
        if ($health.database.status -ne 'up') { throw 'Database unavailable' }
        Write-Output "Health $($health.status), all six listeners on loopback, ready in $($clock.Elapsed.TotalSeconds)s"
        Set-Content shutdown 'stop'
        if (-not $process.WaitForExit(60000) -or $process.ExitCode -ne 0) { throw 'Shutdown failed' }
        Remove-Item ready,shutdown
    } catch {
        Get-Content server.log,error.log -Tail 32 | ForEach-Object { $_.Replace($env:PGPASSWORD, '[redacted]') }
        throw
    }
}
function Invoke-Sql($Query) {
    & "$pg/psql.exe" -X -v ON_ERROR_STOP=1 -Atc $Query
}
foreach ($boot in 1,2) {
    & "$pg/pg_ctl.exe" -D world -l pg.log -o '-h 127.0.0.1 -p 55436' -w start
    try {
        Test-Boot
        if ((Invoke-Sql "SELECT count(*) FROM realms") -ne '1' -or
            (Invoke-Sql "SELECT address FROM realms") -ne '127.0.0.1') { throw 'Wrong realm list' }
        if ($boot -eq 1) {
            Invoke-Sql 'CREATE TABLE proof_save AS SELECT 3561 AS marker'
            & "$pg/pg_dump.exe" -Fc -f backup.dump
        } else {
            if ((Invoke-Sql 'SELECT marker FROM proof_save') -ne '3561') { throw 'Restart lost the marker' }
            Invoke-Sql 'CREATE DATABASE restored'
            & "$pg/pg_restore.exe" --exit-on-error -d restored backup.dump
            if ((& "$pg/psql.exe" -X -d restored -Atc 'SELECT marker FROM proof_save') -ne '3561') {
                throw 'Restore lost the marker'
            }
        }
    } finally {
        & "$pg/pg_ctl.exe" -D world -m fast -w stop
    }
}
Write-Output 'PASS Windows release, restart and restore'
