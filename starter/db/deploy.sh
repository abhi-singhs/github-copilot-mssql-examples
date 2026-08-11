#!/usr/bin/env bash
#
# deploy.sh - build the Meridian FS capstone database from scripts.
#
#   ./deploy.sh                 deploy starter + your work + seed
#   ./deploy.sh --starter-only  deploy only what shipped with the exercise
#   ./deploy.sh --reset         drop the database first, then deploy
#
# Environment (all optional):
#   MSSQL_HOST      default localhost
#   MSSQL_PORT      default 11433
#   MSSQL_USER      default sa
#   MSSQL_PASSWORD  default Capstone!Local1
#
# Deployment order is fixed and documented (NFR-O3). Scripts are idempotent
# and re-runnable (NFR-M7) - if yours are not, this script will tell you.

set -euo pipefail

HOST="${MSSQL_HOST:-localhost}"
PORT="${MSSQL_PORT:-11433}"
USER="${MSSQL_USER:-sa}"
PASSWORD="${MSSQL_PASSWORD:-Capstone!Local1}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

STARTER_ONLY=0
RESET=0
for arg in "$@"; do
  case "$arg" in
    --starter-only) STARTER_ONLY=1 ;;
    --reset)        RESET=1 ;;
    -h|--help)      sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# ---------------------------------------------------------------------------
# Locate sqlcmd. Prefer a local install; fall back to the running container.
# ---------------------------------------------------------------------------
if command -v sqlcmd >/dev/null 2>&1; then
  run_sql() { sqlcmd -S "${HOST},${PORT}" -U "$USER" -P "$PASSWORD" -C -b -I -i "$1"; }
  run_q()   { sqlcmd -S "${HOST},${PORT}" -U "$USER" -P "$PASSWORD" -C -b -I -h -1 -W -Q "$1"; }
elif docker ps --format '{{.Names}}' 2>/dev/null | grep -q '^mfs-mssql$'; then
  echo "sqlcmd not found locally - using the one inside the mfs-mssql container."
  run_sql() {
    docker exec -i mfs-mssql /opt/mssql-tools18/bin/sqlcmd \
      -S localhost -U "$USER" -P "$PASSWORD" -C -b -I < "$1"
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
  docker compose up -d
EOF
  exit 1
fi

apply() {
  local f="$1"
  [ -f "$f" ] || return 0
  printf '  %-58s' "$(basename "$f")"
  if run_sql "$f" > /tmp/mfs-deploy.log 2>&1; then
    echo "ok"
  else
    echo "FAILED"
    echo "---------------------------------------------------------------"
    cat /tmp/mfs-deploy.log
    echo "---------------------------------------------------------------"
    exit 1
  fi
}

apply_dir() {
  local d="$1"
  [ -d "$d" ] || return 0
  local found=0
  while IFS= read -r f; do
    found=1
    apply "$f"
  done < <(find "$d" -maxdepth 1 -name '*.sql' -type f | LC_ALL=C sort)
  [ "$found" -eq 1 ] || echo "  (nothing in $(basename "$d") yet)"
}

echo "Waiting for SQL Server at ${HOST}:${PORT} ..."
for i in $(seq 1 40); do
  if run_q "SELECT 1" >/dev/null 2>&1; then break; fi
  if [ "$i" -eq 40 ]; then echo "ERROR: SQL Server did not become ready." >&2; exit 1; fi
  sleep 5
done
echo "Connected."
echo

if [ "$RESET" -eq 1 ]; then
  echo "Dropping MeridianFS ..."
  run_q "IF DB_ID('MeridianFS') IS NOT NULL BEGIN ALTER DATABASE MeridianFS SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE MeridianFS; END" >/dev/null
  echo
fi

echo "1. Database and schemas"
apply "${SCRIPT_DIR}/00-database.sql"

echo "2. Starter schema (shipped with the template)"
apply_dir "${SCRIPT_DIR}/schema"

echo "3. Legacy island (frozen - Challenge 8)"
apply "${REPO_ROOT}/starter/legacy/00-legacy-schema.sql"
apply "${REPO_ROOT}/starter/legacy/usp_ConsumeParts_Legacy.sql"

# Seed before the participant scripts, so their migrations run against
# populated tables - which is what happens in real life.
echo "4. Starter seed data"
apply "${REPO_ROOT}/starter/data/seed.sql"

if [ "$STARTER_ONLY" -eq 0 ]; then
  echo "5. Your schema          (db/schema/)"
  apply_dir "${REPO_ROOT}/db/schema"

  echo "6. Your programmability (db/programmability/)"
  apply_dir "${REPO_ROOT}/db/programmability"

  echo "7. Your security        (db/security/)"
  apply_dir "${REPO_ROOT}/db/security"

  # db/data/ holds your own seed. generate-volume.sql is deliberately excluded:
  # it is slow, and tools/self-check.sh runs it separately.
  echo "8. Your data            (db/data/, excluding generate-volume.sql)"
  if [ -d "${REPO_ROOT}/db/data" ]; then
    found=0
    while IFS= read -r f; do
      [ "$(basename "$f")" = "generate-volume.sql" ] && continue
      found=1
      apply "$f"
    done < <(find "${REPO_ROOT}/db/data" -maxdepth 1 -name '*.sql' -type f | LC_ALL=C sort)
    [ "$found" -eq 1 ] || echo "  (nothing in db/data yet)"
  else
    echo "  (nothing in db/data yet)"
  fi
fi

echo
echo "Deployed. Object counts:"
run_q "USE MeridianFS;
SELECT CAST(s.name AS varchar(20)) COLLATE DATABASE_DEFAULT + '.'
     + CAST(o.type_desc AS varchar(30)) COLLATE DATABASE_DEFAULT + ' = '
     + CAST(COUNT(*) AS varchar(10))
FROM sys.objects o JOIN sys.schemas s ON s.schema_id = o.schema_id
WHERE o.is_ms_shipped = 0 AND o.type IN ('U','V','P','FN','IF','TF','TR')
GROUP BY s.name, o.type_desc ORDER BY 1;"
