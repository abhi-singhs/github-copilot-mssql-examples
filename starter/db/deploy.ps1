<#
.SYNOPSIS
    Build the Meridian FS capstone database from scripts. Windows equivalent of deploy.sh.

.DESCRIPTION
    Deployment order is fixed and documented (NFR-O3). Scripts are idempotent
    and re-runnable (NFR-M7) - if yours are not, this script will tell you.

    Prefers a local sqlcmd; falls back to the one inside the mfs-mssql container.

.PARAMETER StarterOnly
    Deploy only what shipped with the exercise, not your own db/ scripts.

.PARAMETER Reset
    Drop the database first, then deploy.

.EXAMPLE
    .\deploy.ps1
.EXAMPLE
    .\deploy.ps1 -Reset

.NOTES
    Environment (all optional):
      MSSQL_HOST      default localhost
      MSSQL_PORT      default 11433
      MSSQL_USER      default sa
      MSSQL_PASSWORD  default Capstone!Local1
#>
[CmdletBinding()]
param(
    [switch] $StarterOnly,
    [switch] $Reset
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 pipes text to native commands using $OutputEncoding,
# which defaults to ASCII there - every non-ASCII character in a participant's
# .sql file would silently become '?'. PowerShell 6+ already defaults to UTF-8.
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

# Fatal exit that does NOT raise a terminating PowerShell error. Write-Error
# under 'Stop' propagates to whatever called this script, which would abort
# self-check.ps1 instead of letting it record the failure and carry on.
function Exit-Fatal {
    param([string] $Message)
    # -ErrorAction Continue keeps this non-terminating regardless of the script's
    # $ErrorActionPreference, so it does not abort a caller such as
    # self-check.ps1. It stays on PowerShell's error stream, which means `*>`
    # redirection in the caller actually captures it into the log file.
    Write-Error -Message $Message -ErrorAction Continue
    exit 1
}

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

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot  = Split-Path -Parent (Split-Path -Parent $ScriptDir)
$Container = 'mfs-mssql'

# ---------------------------------------------------------------------------
# Locate sqlcmd. Prefer a local install; fall back to the running container.
# ---------------------------------------------------------------------------
# Is the capstone container up? Kept in a function so the stderr from a stopped
# Docker daemon cannot terminate the script under $ErrorActionPreference='Stop'.
function Test-ContainerRunning {
    $ErrorActionPreference = 'Continue'
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { return $false }
    $names = & docker ps --format '{{.Names}}' 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $names) { return $false }
    return (@($names) -contains $Container)
}

$HaveSqlcmd = $null -ne (Get-Command sqlcmd -ErrorAction SilentlyContinue)

$HaveContainer = $false
if (-not $HaveSqlcmd) { $HaveContainer = Test-ContainerRunning }

if (-not $HaveSqlcmd -and -not $HaveContainer) {
    Exit-Fatal @"
ERROR: no way to reach SQL Server.

Either install sqlcmd:
  https://learn.microsoft.com/sql/tools/sqlcmd/sqlcmd-utility
or start the container first:
  docker compose -f starter/db/docker-compose.yml up -d
"@
}

if (-not $HaveSqlcmd) {
    Write-Host "sqlcmd not found locally - using the one inside the $Container container."
}

# Run a .sql file. Returns $true on success. Output is captured, not echoed.
#
# $ErrorActionPreference is forced to Continue for the duration: on Windows
# PowerShell 5.1, merging a native command's stderr with 2>&1 under 'Stop'
# turns the first stderr line into a terminating NativeCommandError, so this
# would throw instead of returning $false. Success is judged by $LASTEXITCODE.
function Invoke-SqlFile {
    param([string] $Path)
    $ErrorActionPreference = 'Continue'
    if ($HaveSqlcmd) {
        $out = & sqlcmd -S "$DbHost,$Port" -U $User -P $Password -C -b -I -i $Path 2>&1
    }
    else {
        $out = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | & docker exec -i $Container `
            /opt/mssql-tools18/bin/sqlcmd -S localhost -U $User -P $Password -C -b -I 2>&1
    }
    $script:LastSqlOutput = ($out | Out-String)
    return ($LASTEXITCODE -eq 0)
}

# Run an ad-hoc query. Sets $script:LastQueryOk; returns the output text.
function Invoke-SqlQuery {
    param([string] $Query)
    $ErrorActionPreference = 'Continue'
    if ($HaveSqlcmd) {
        $out = & sqlcmd -S "$DbHost,$Port" -U $User -P $Password -C -b -I -h -1 -W -Q $Query 2>&1
    }
    else {
        $out = & docker exec -i $Container /opt/mssql-tools18/bin/sqlcmd `
            -S localhost -U $User -P $Password -C -b -I -h -1 -W -Q $Query 2>&1
    }
    $script:LastQueryOk = ($LASTEXITCODE -eq 0)
    if (-not $script:LastQueryOk) { return '' }
    return ($out | Out-String)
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

function Invoke-Step {
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $label = Split-Path -Leaf $Path
    Write-Host ("  {0,-58}" -f $label) -NoNewline
    if (Invoke-SqlFile -Path $Path) {
        Write-Host 'ok'
    }
    else {
        Write-Host 'FAILED'
        Write-Host '---------------------------------------------------------------'
        Write-Host $script:LastSqlOutput
        Write-Host '---------------------------------------------------------------'
        exit 1
    }
}

function Invoke-StepDirectory {
    param([string] $Directory, [string] $EmptyLabel)
    $files = @(Get-SqlFilesOrdinal -Directory $Directory)
    if ($files.Count -eq 0) {
        Write-Host "  (nothing in $EmptyLabel yet)"
        return
    }
    foreach ($f in $files) { Invoke-Step -Path $f }
}

# ---------------------------------------------------------------------------
Write-Host "Waiting for SQL Server at ${DbHost}:${Port} ..."
$ready = $false
for ($i = 1; $i -le 40; $i++) {
    $probe = Invoke-SqlQuery -Query 'SELECT 1'
    if ($script:LastQueryOk -and $probe -match '(?m)^\s*1\s*$') { $ready = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ready) {
    Exit-Fatal 'ERROR: SQL Server did not become ready.'
}
Write-Host 'Connected.'
Write-Host ''

if ($Reset) {
    Write-Host 'Dropping MeridianFS ...'
    $null = Invoke-SqlQuery -Query @"
IF DB_ID('MeridianFS') IS NOT NULL
BEGIN
    ALTER DATABASE MeridianFS SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE MeridianFS;
END
"@
    Write-Host ''
}

Write-Host '1. Database and schemas'
Invoke-Step -Path (Join-Path $ScriptDir '00-database.sql')

Write-Host '2. Starter schema (shipped with the exercise)'
Invoke-StepDirectory -Directory (Join-Path $ScriptDir 'schema') -EmptyLabel 'schema'

Write-Host '3. Legacy island (frozen - Challenge 8)'
Invoke-Step -Path (Join-Path $RepoRoot 'starter/legacy/00-legacy-schema.sql')
Invoke-Step -Path (Join-Path $RepoRoot 'starter/legacy/usp_ConsumeParts_Legacy.sql')

# Seed before the participant scripts, so their migrations run against
# populated tables - which is what happens in real life.
Write-Host '4. Starter seed data'
Invoke-Step -Path (Join-Path $RepoRoot 'starter/data/seed.sql')

if (-not $StarterOnly) {
    Write-Host '5. Your schema          (db/schema/)'
    Invoke-StepDirectory -Directory (Join-Path $RepoRoot 'db/schema') -EmptyLabel 'db/schema'

    Write-Host '6. Your programmability (db/programmability/)'
    Invoke-StepDirectory -Directory (Join-Path $RepoRoot 'db/programmability') -EmptyLabel 'db/programmability'

    Write-Host '7. Your security        (db/security/)'
    Invoke-StepDirectory -Directory (Join-Path $RepoRoot 'db/security') -EmptyLabel 'db/security'

    # db/data/ holds your own seed. generate-volume.sql is deliberately excluded:
    # it is slow, and tools/self-check.ps1 runs it separately.
    Write-Host '8. Your data            (db/data/, excluding generate-volume.sql)'
    $dataFiles = @(Get-SqlFilesOrdinal -Directory (Join-Path $RepoRoot 'db/data') |
                   Where-Object { (Split-Path -Leaf $_) -ne 'generate-volume.sql' })
    if ($dataFiles.Count -eq 0) {
        Write-Host '  (nothing in db/data yet)'
    }
    else {
        foreach ($f in $dataFiles) { Invoke-Step -Path $f }
    }
}

Write-Host ''
Write-Host 'Deployed. Object counts:'
Invoke-SqlQuery -Query @"
USE MeridianFS;
SELECT CAST(s.name AS varchar(20)) COLLATE DATABASE_DEFAULT + '.'
     + CAST(o.type_desc AS varchar(30)) COLLATE DATABASE_DEFAULT + ' = '
     + CAST(COUNT(*) AS varchar(10))
FROM sys.objects o JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE o.is_ms_shipped = 0 AND o.type IN ('U','V','P','FN','IF','TF','TR')
GROUP BY s.name, o.type_desc ORDER BY 1;
"@
exit 0
