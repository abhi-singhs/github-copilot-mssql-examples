#!/usr/bin/env bash
#
# install-tsqlt.sh - install the tSQLt test framework into MeridianFS.
#
#   ./tools/install-tsqlt.sh          install if not already present
#   ./tools/install-tsqlt.sh --force  reinstall even if it is present
#
# Environment (all optional):
#   MSSQL_HOST      default localhost
#   MSSQL_PORT      default 11433
#   MSSQL_USER      default sa
#   MSSQL_PASSWORD  default Capstone!Local1
#
# tSQLt is not redistributed in this repository - it is downloaded from
# tsqlt.org at install time. That needs network access. If you are working
# offline, download tSQLt yourself and point TSQLT_CLASS_SQL at the extracted
# tSQLt.class.sql:
#
#   TSQLT_CLASS_SQL=/path/to/tSQLt.class.sql ./tools/install-tsqlt.sh
#
# CLR strict security off and TRUSTWORTHY ON are acceptable on a disposable
# local test container. They are not acceptable in production - which is worth
# a sentence in your Challenge 10 write-up.

set -uo pipefail

HOST="${MSSQL_HOST:-localhost}"
PORT="${MSSQL_PORT:-11433}"
USER="${MSSQL_USER:-sa}"
PASSWORD="${MSSQL_PASSWORD:-Capstone!Local1}"

FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force)   FORCE=1 ;;
    -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# ---------------------------------------------------------------------------
# Locate sqlcmd. Prefer a local install; fall back to the running container.
# Same detection as starter/db/deploy.sh.
# ---------------------------------------------------------------------------
if command -v sqlcmd >/dev/null 2>&1; then
  run_sql() { sqlcmd -S "${HOST},${PORT}" -U "$USER" -P "$PASSWORD" -C -b -I -d MeridianFS -i "$1"; }
  run_q()   { sqlcmd -S "${HOST},${PORT}" -U "$USER" -P "$PASSWORD" -C -b -I -h -1 -W -Q "$1"; }
elif docker ps --format '{{.Names}}' 2>/dev/null | grep -q '^mfs-mssql$'; then
  run_sql() {
    docker exec -i mfs-mssql /opt/mssql-tools18/bin/sqlcmd \
      -S localhost -U "$USER" -P "$PASSWORD" -C -b -I -d MeridianFS < "$1"
  }
  run_q() {
    docker exec -i mfs-mssql /opt/mssql-tools18/bin/sqlcmd \
      -S localhost -U "$USER" -P "$PASSWORD" -C -b -I -h -1 -W -Q "$1"
  }
else
  cat >&2 <<'EOF'
ERROR: no way to reach SQL Server.

Either install sqlcmd:
  https://learn.microsoft.com/sql/tools/sqlcmd/sqlcmd-utility
or start the container first:
  docker compose -f starter/db/docker-compose.yml up -d
EOF
  exit 1
fi

if ! run_q "SELECT 1" >/dev/null 2>&1; then
  echo "ERROR: SQL Server is not answering at ${HOST}:${PORT}." >&2
  exit 1
fi

if ! run_q "SELECT CASE WHEN DB_ID('MeridianFS') IS NULL THEN 0 ELSE 1 END" 2>/dev/null \
     | grep -q '^1'; then
  echo "ERROR: database MeridianFS does not exist. Run ./starter/db/deploy.sh first." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Already installed?
# ---------------------------------------------------------------------------
installed() {
  run_q "USE MeridianFS;
         SELECT CASE WHEN OBJECT_ID('tSQLt.Run') IS NULL THEN 0 ELSE 1 END" 2>/dev/null \
    | grep -q '^1'
}

if [ "$FORCE" -eq 0 ] && installed; then
  echo "tSQLt is already installed in MeridianFS. Nothing to do (--force to reinstall)."
  exit 0
fi

# ---------------------------------------------------------------------------
# Prerequisites: CLR on, strict security off, database trustworthy.
# ---------------------------------------------------------------------------
echo "Enabling CLR and marking MeridianFS trustworthy ..."
if ! run_q "EXEC sp_configure 'show advanced options', 1; RECONFIGURE;
            EXEC sp_configure 'clr enabled', 1;           RECONFIGURE;
            EXEC sp_configure 'clr strict security', 0;   RECONFIGURE;
            ALTER DATABASE MeridianFS SET TRUSTWORTHY ON;" >/dev/null 2>&1; then
  echo "ERROR: could not configure CLR. Are you connecting as a sysadmin?" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Obtain tSQLt.class.sql - from TSQLT_CLASS_SQL if supplied, else download.
# ---------------------------------------------------------------------------
CLASS="${TSQLT_CLASS_SQL:-}"

if [ -n "$CLASS" ]; then
  if [ ! -f "$CLASS" ]; then
    echo "ERROR: TSQLT_CLASS_SQL is set but '$CLASS' does not exist." >&2
    exit 1
  fi
  echo "Using tSQLt from ${CLASS}"
else
  WORKDIR="$(mktemp -d)"
  trap 'rm -rf "$WORKDIR"' EXIT

  echo "Downloading tSQLt from tsqlt.org ..."
  if ! curl -fsSL -o "${WORKDIR}/tsqlt.zip" https://tsqlt.org/download/tsqlt/; then
    cat >&2 <<'EOF'
ERROR: could not download tSQLt.

If you are offline, download it on a machine that is not, then:
  TSQLT_CLASS_SQL=/path/to/tSQLt.class.sql ./tools/install-tsqlt.sh
EOF
    exit 1
  fi

  # The archive uses backslash path separators, so unzip warns and exits 1.
  # The extraction still succeeds; check for the file rather than the exit code.
  unzip -o -q "${WORKDIR}/tsqlt.zip" -d "${WORKDIR}/tsqlt" || true
  # Prefer the shallowest match: the real release has it at the root, and
  # picking deterministically beats taking whatever find yields first.
  CLASS="$(find "${WORKDIR}/tsqlt" -iname 'tSQLt.class.sql' \
           | awk -F/ '{print NF"\t"$0}' | LC_ALL=C sort -n | head -1 | cut -f2-)"
  if [ -z "$CLASS" ]; then
    echo "ERROR: tSQLt.class.sql not found in the download." >&2
    exit 1
  fi
fi

echo "Installing tSQLt into MeridianFS ..."
if ! run_sql "$CLASS" >/tmp/mfs-tsqlt.log 2>&1; then
  echo "ERROR: tSQLt install failed. Last 20 lines:" >&2
  tail -20 /tmp/mfs-tsqlt.log >&2
  exit 1
fi

if installed; then
  echo "tSQLt installed. Run your tests with:  EXEC tSQLt.Run 'MFS';"
  exit 0
fi

echo "ERROR: install completed but tSQLt.Run is still missing." >&2
exit 1
