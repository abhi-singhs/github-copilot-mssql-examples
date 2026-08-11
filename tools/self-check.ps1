<#
.SYNOPSIS
    Deploy, test, and score your capstone locally. Windows equivalent of self-check.sh.

.DESCRIPTION
    -Deploy runs the full pipeline: deploy twice (the second pass proves
    idempotency), install tSQLt if it is missing, deploy your tests, then run
    your volume generator. Without it, scoring assumes the database is already
    in the state you want graded.

    This never fails. It tells you where you are.

.PARAMETER Challenge
    Score only this challenge (1-10).

.PARAMETER Deploy
    Deploy, install tSQLt, deploy tests and generate volume before scoring.

.EXAMPLE
    .\tools\self-check.ps1
.EXAMPLE
    .\tools\self-check.ps1 -Challenge 3
.EXAMPLE
    .\tools\self-check.ps1 -Deploy

.NOTES
    Environment (all optional):
      MSSQL_HOST      default localhost
      MSSQL_PORT      default 11433
      MSSQL_USER      default sa
      MSSQL_PASSWORD  default Capstone!Local1
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 10)]
    [int] $Challenge = 0,
    [switch] $Deploy
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'

# Windows PowerShell 5.1 pipes text to native commands using $OutputEncoding,
# which defaults to ASCII there - every non-ASCII character in a participant's
# .sql file would silently become '?'. PowerShell 6+ already defaults to UTF-8.
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

# Unlike `export` in bash, $env: assignments live on the host PowerShell process
# and outlive this script, so a later plain run would score a stale deploy
# result. Remember the originals and put them back on the way out.
$OrigDeployOk   = $env:CAPSTONE_DEPLOY_OK
$OrigRedeployOk = $env:CAPSTONE_REDEPLOY_OK

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot  = Split-Path -Parent $ScriptDir
Set-Location -LiteralPath $RepoRoot

function Get-EnvOrDefault {
    param([string] $Name, [string] $Default)
    $v = [Environment]::GetEnvironmentVariable($Name)
    if ([string]::IsNullOrEmpty($v)) { return $Default }
    return $v
}

$DbHost   = Get-EnvOrDefault 'MSSQL_HOST'     'localhost'
$Port     = Get-EnvOrDefault 'MSSQL_PORT'     '11433'
$User     = Get-EnvOrDefault 'MSSQL_USER'     'sa'
$Password = Get-EnvOrDefault 'MSSQL_PASSWORD' 'Capstone!Local1'
$Container = 'mfs-mssql'

# ---------------------------------------------------------------------------
# Python is required for the scorecard.
# ---------------------------------------------------------------------------
$Python = $null
foreach ($candidate in @('python3', 'python', 'py')) {
    if (Get-Command $candidate -ErrorAction SilentlyContinue) { $Python = $candidate; break }
}
if (-not $Python) {
    Write-Host 'ERROR: Python 3 is required and was not found on PATH.'
    exit 1
}

# ---------------------------------------------------------------------------
# Is anything listening?
# ---------------------------------------------------------------------------
$HaveSqlcmd = $null -ne (Get-Command sqlcmd -ErrorAction SilentlyContinue)

# Kept in a function so the stderr from a stopped Docker daemon cannot surface
# as a terminating error.
function Test-ContainerRunning {
    $ErrorActionPreference = 'Continue'
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { return $false }
    $names = & docker ps --format '{{.Names}}' 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $names) { return $false }
    return (@($names) -contains $Container)
}

$HaveContainer = Test-ContainerRunning
if (-not $HaveSqlcmd -and -not $HaveContainer) {
    Write-Host @"
No SQL Server reachable, so every database check will score zero.

Start it with:
    docker compose -f starter/db/docker-compose.yml up -d
    .\starter\db\deploy.ps1

"@
}

# Apply one .sql file to MeridianFS. Prefers a local sqlcmd, falls back to the
# one inside the container - the same detection deploy.ps1 uses.
#
# $ErrorActionPreference is forced to Continue for the duration: on Windows
# PowerShell 5.1, merging a native command's stderr with 2>&1 under 'Stop'
# turns the first stderr line into a terminating NativeCommandError.
function Invoke-SqlFileInDb {
    param([string] $Path)
    $ErrorActionPreference = 'Continue'
    if ($HaveSqlcmd) {
        $null = & sqlcmd -S "$DbHost,$Port" -U $User -P $Password -C -b -I -d MeridianFS -i $Path 2>&1
    }
    else {
        $null = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | & docker exec -i $Container `
            /opt/mssql-tools18/bin/sqlcmd -S localhost -U $User -P $Password -C -b -I -d MeridianFS 2>&1
    }
    return ($LASTEXITCODE -eq 0)
}

# Ordinal sort, to match `LC_ALL=C sort` on the bash side exactly.
function Get-SqlFilesOrdinal {
    param([string] $Directory)
    if (-not (Test-Path -LiteralPath $Directory)) { return @() }
    $files = @(Get-ChildItem -LiteralPath $Directory -Filter '*.sql' -File -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { return @() }
    $names = [string[]] ($files | ForEach-Object { $_.Name })
    [Array]::Sort($names, [StringComparer]::Ordinal)
    return $names | ForEach-Object { Join-Path $Directory $_ }
}

# Run a child script, capturing all streams to a log. Returns $true on success.
# Wrapped in try/catch as belt and braces: a child that raises a terminating
# error must still leave this script running, exactly as the bash version does.
function Invoke-Child {
    param([string] $Path, [string] $LogPath, [string[]] $Arguments = @())
    try {
        & $Path @Arguments *> $LogPath
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        $_ | Out-String | Out-File -FilePath $LogPath -Append
        return $false
    }
}

# ---------------------------------------------------------------------------
# Optional deploy, recording the result for the scorecard
# ---------------------------------------------------------------------------
if ($Deploy) {
    $deployScript = Join-Path $RepoRoot 'starter/db/deploy.ps1'
    $log1 = Join-Path ([System.IO.Path]::GetTempPath()) 'mfs-deploy1.log'
    $log2 = Join-Path ([System.IO.Path]::GetTempPath()) 'mfs-deploy2.log'

    Write-Host 'Deploying (pass 1 of 2)...'
    if (Invoke-Child -Path $deployScript -LogPath $log1) {
        $env:CAPSTONE_DEPLOY_OK = '1'
        Write-Host '  pass 1 ok'
    }
    else {
        $env:CAPSTONE_DEPLOY_OK = '0'
        Write-Host "  pass 1 FAILED - see $log1"
        Get-Content -LiteralPath $log1 -Tail 20 -ErrorAction SilentlyContinue |
            ForEach-Object { Write-Host $_ }
    }

    Write-Host 'Deploying (pass 2 of 2 - idempotency)...'
    if (Invoke-Child -Path $deployScript -LogPath $log2) {
        $env:CAPSTONE_REDEPLOY_OK = '1'
        Write-Host '  pass 2 ok'
    }
    else {
        $env:CAPSTONE_REDEPLOY_OK = '0'
        Write-Host '  pass 2 FAILED - your scripts are not re-runnable (NFR-M7)'
        Get-Content -LiteralPath $log2 -Tail 20 -ErrorAction SilentlyContinue |
            ForEach-Object { Write-Host $_ }
    }

    # tSQLt is not part of deploy.ps1 - it is a test dependency, not schema.
    # Install it once; the installer is a no-op when it is already there.
    Write-Host 'Checking tSQLt...'
    $tsqltLog = Join-Path ([System.IO.Path]::GetTempPath()) 'mfs-tsqlt-install.log'
    if (Invoke-Child -Path (Join-Path $ScriptDir 'install-tsqlt.ps1') -LogPath $tsqltLog) {
        Write-Host '  ok'
    }
    else {
        Write-Host "  FAILED - challenge 6 will score zero. See $tsqltLog"
        Get-Content -LiteralPath $tsqltLog -Tail 5 -ErrorAction SilentlyContinue |
            ForEach-Object { Write-Host $_ }
    }

    # Your tests, in filename order. A failing test file is not fatal here -
    # the scorecard reports the pass rate.
    $testFiles = @(Get-SqlFilesOrdinal -Directory (Join-Path $RepoRoot 'tests'))
    if ($testFiles.Count -gt 0) {
        Write-Host 'Deploying your tests...'
        foreach ($f in $testFiles) {
            $name = Split-Path -Leaf $f
            if (Invoke-SqlFileInDb -Path $f) { Write-Host "  $name ok" } else { Write-Host "  $name FAILED" }
        }
    }

    $volume = Join-Path $RepoRoot 'db/data/generate-volume.sql'
    if (Test-Path -LiteralPath $volume) {
        Write-Host 'Running your volume generator...'
        if (Invoke-SqlFileInDb -Path $volume) { Write-Host '  ok' } else { Write-Host '  FAILED' }
    }
    Write-Host ''
}

# ---------------------------------------------------------------------------
# Score
# ---------------------------------------------------------------------------
$scoreArgs = @((Join-Path $ScriptDir 'scorecard.py'), '--json', 'scorecard.json')
if (-not $Deploy)     { $scoreArgs += '--no-deploy' }
if ($Challenge -gt 0) { $scoreArgs += @('--challenge', "$Challenge") }

# The scorecard prints emoji. Without these two, Windows encodes Python's stdout
# as the ANSI code page (raising UnicodeEncodeError) and decodes it as the OEM
# one (mojibake). Both are restored afterwards.
$OrigPyIoEnc  = $env:PYTHONIOENCODING
$OrigConsoleEnc = [Console]::OutputEncoding
try {
    $env:PYTHONIOENCODING = 'utf-8'
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

    $output = & $Python @scoreArgs
}
finally {
    $env:PYTHONIOENCODING = $OrigPyIoEnc
    try { [Console]::OutputEncoding = $OrigConsoleEnc } catch { }
    # Restore the deploy flags so a later run in this same window is not scored
    # against this run's results.
    $env:CAPSTONE_DEPLOY_OK   = $OrigDeployOk
    $env:CAPSTONE_REDEPLOY_OK = $OrigRedeployOk
}

$output | ForEach-Object { Write-Host $_ }

# Written via .NET rather than Out-File: -Encoding utf8 emits a BOM on Windows
# PowerShell 5.1 but not on 7, and the two should produce the same bytes.
$text = ($output -join [Environment]::NewLine) + [Environment]::NewLine
[System.IO.File]::WriteAllText(
    (Join-Path $RepoRoot 'scorecard.md'), $text, (New-Object System.Text.UTF8Encoding($false)))

Write-Host ''
Write-Host 'Written: scorecard.md, scorecard.json (both gitignored)'
exit 0
