<#
.SYNOPSIS
    Install the tSQLt test framework into MeridianFS. Windows equivalent of install-tsqlt.sh.

.DESCRIPTION
    tSQLt is not redistributed with these materials - it is downloaded from
    tsqlt.org at install time, which needs network access. If you are working
    offline, download tSQLt yourself and point TSQLT_CLASS_SQL at the extracted
    tSQLt.class.sql:

        $env:TSQLT_CLASS_SQL = 'C:\path\to\tSQLt.class.sql'
        .\tools\install-tsqlt.ps1

    CLR strict security off and TRUSTWORTHY ON are acceptable on a disposable
    local test container. They are not acceptable in production - which is worth
    a sentence in your Challenge 10 write-up.

.PARAMETER Force
    Reinstall even when tSQLt is already present.

.EXAMPLE
    .\tools\install-tsqlt.ps1

.NOTES
    Environment (all optional):
      MSSQL_HOST      default localhost
      MSSQL_PORT      default 11433
      MSSQL_USER      default sa
      MSSQL_PASSWORD  default Capstone!Local1
#>
[CmdletBinding()]
param(
    [switch] $Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 pipes text to native commands using $OutputEncoding,
# which defaults to ASCII there - every non-ASCII character would silently
# become '?'. PowerShell 6+ already defaults to UTF-8.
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
No way to reach SQL Server.

Either install sqlcmd:
  https://learn.microsoft.com/sql/tools/sqlcmd/sqlcmd-utility
or start the container first:
  docker compose -f starter/db/docker-compose.yml up -d
"@
}

# $ErrorActionPreference is forced to Continue for the duration: on Windows
# PowerShell 5.1, merging a native command's stderr with 2>&1 under 'Stop'
# turns the first stderr line into a terminating NativeCommandError.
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

function Invoke-SqlFileInDb {
    param([string] $Path)
    $ErrorActionPreference = 'Continue'
    if ($HaveSqlcmd) {
        $out = & sqlcmd -S "$DbHost,$Port" -U $User -P $Password -C -b -I -d MeridianFS -i $Path 2>&1
    }
    else {
        $out = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | & docker exec -i $Container `
            /opt/mssql-tools18/bin/sqlcmd -S localhost -U $User -P $Password -C -b -I -d MeridianFS 2>&1
    }
    $script:LastSqlOutput = ($out | Out-String)
    return ($LASTEXITCODE -eq 0)
}

if ((Invoke-SqlQuery -Query 'SELECT 1') -notmatch '1') {
    Exit-Fatal "SQL Server is not answering at ${DbHost}:${Port}."
}

$dbCheck = Invoke-SqlQuery -Query "SELECT CASE WHEN DB_ID('MeridianFS') IS NULL THEN 0 ELSE 1 END"
if ($dbCheck -notmatch '(?m)^\s*1\s*$') {
    Exit-Fatal 'Database MeridianFS does not exist. Run .\starter\db\deploy.ps1 first.'
}

function Test-TSqltInstalled {
    $out = Invoke-SqlQuery -Query @"
USE MeridianFS;
SELECT CASE WHEN OBJECT_ID('tSQLt.Run') IS NULL THEN 0 ELSE 1 END
"@
    return ($out -match '(?m)^\s*1\s*$')
}

if (-not $Force -and (Test-TSqltInstalled)) {
    Write-Host 'tSQLt is already installed in MeridianFS. Nothing to do (-Force to reinstall).'
    exit 0
}

# ---------------------------------------------------------------------------
# Prerequisites: CLR on, strict security off, database trustworthy.
# ---------------------------------------------------------------------------
Write-Host 'Enabling CLR and marking MeridianFS trustworthy ...'
$null = Invoke-SqlQuery -Query @"
EXEC sp_configure 'show advanced options', 1; RECONFIGURE;
EXEC sp_configure 'clr enabled', 1;           RECONFIGURE;
EXEC sp_configure 'clr strict security', 0;   RECONFIGURE;
ALTER DATABASE MeridianFS SET TRUSTWORTHY ON;
"@
if (-not $script:LastQueryOk) {
    Exit-Fatal 'Could not configure CLR. Are you connecting as a sysadmin?'
}

# ---------------------------------------------------------------------------
# Obtain tSQLt.class.sql - from TSQLT_CLASS_SQL if supplied, else download.
# ---------------------------------------------------------------------------
$ClassFile = [Environment]::GetEnvironmentVariable('TSQLT_CLASS_SQL')
$WorkDir = $null

try {
    if (-not [string]::IsNullOrEmpty($ClassFile)) {
        if (-not (Test-Path -LiteralPath $ClassFile)) {
            Exit-Fatal "TSQLT_CLASS_SQL is set but '$ClassFile' does not exist."
        }
        Write-Host "Using tSQLt from $ClassFile"
    }
    else {
        $WorkDir = Join-Path ([System.IO.Path]::GetTempPath()) ("tsqlt-" + [Guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $WorkDir -Force
        $zipPath = Join-Path $WorkDir 'tsqlt.zip'

        Write-Host 'Downloading tSQLt from tsqlt.org ...'
        try {
            # Windows PowerShell 5.1 negotiates TLS 1.0/1.1 by default, which
            # modern hosts refuse. Opt in to TLS 1.2 before the request; PS 7
            # already does the right thing and is unaffected.
            try {
                [Net.ServicePointManager]::SecurityProtocol =
                    [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            }
            catch { }

            $oldPref = $ProgressPreference
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri 'https://tsqlt.org/download/tsqlt/' -OutFile $zipPath -UseBasicParsing
            $ProgressPreference = $oldPref
        }
        catch {
            Exit-Fatal @"
Could not download tSQLt: $($_.Exception.Message)

If you are offline, download it on a machine that is not, then:
  `$env:TSQLT_CLASS_SQL = 'C:\path\to\tSQLt.class.sql'
  .\tools\install-tsqlt.ps1
"@
        }

        # The archive uses backslash path separators, which .NET does not treat
        # as directory separators. Extract entry by entry and normalise, rather
        # than trusting Expand-Archive with it.
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $extractRoot = Join-Path $WorkDir 'tsqlt'
        $null = New-Item -ItemType Directory -Path $extractRoot -Force

        $zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            foreach ($entry in $zip.Entries) {
                if ([string]::IsNullOrEmpty($entry.Name)) { continue }  # directory entry
                $relative = $entry.FullName.Replace('\', '/')
                $target = Join-Path $extractRoot ($relative -replace '/', [System.IO.Path]::DirectorySeparatorChar)
                $targetDir = Split-Path -Parent $target
                if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
                    $null = New-Item -ItemType Directory -Path $targetDir -Force
                }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $target, $true)
            }
        }
        finally {
            $zip.Dispose()
        }

        # Prefer the shallowest match: the real release has it at the root, and
        # picking deterministically beats taking whatever the walk yields first.
        $found = @(Get-ChildItem -LiteralPath $extractRoot -Recurse -File -Filter 'tSQLt.class.sql' |
                   Sort-Object { ($_.FullName.ToCharArray() |
                                  Where-Object { $_ -eq [System.IO.Path]::DirectorySeparatorChar }).Count })
        if ($found.Count -eq 0) {
            Exit-Fatal 'tSQLt.class.sql not found in the download.'
        }
        $ClassFile = $found[0].FullName
    }

    Write-Host 'Installing tSQLt into MeridianFS ...'
    if (-not (Invoke-SqlFileInDb -Path $ClassFile)) {
        Write-Host 'tSQLt install failed. Last of the output:'
        Write-Host $script:LastSqlOutput
        Exit-Fatal 'tSQLt install failed.'
    }

    if (Test-TSqltInstalled) {
        Write-Host "tSQLt installed. Run your tests with:  EXEC tSQLt.Run 'MFS';"
        exit 0
    }

    Exit-Fatal 'Install completed but tSQLt.Run is still missing.'
}
finally {
    if ($WorkDir -and (Test-Path -LiteralPath $WorkDir)) {
        Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
