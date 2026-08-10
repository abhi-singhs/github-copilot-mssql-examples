#!/usr/bin/env bash
#
# self-check.sh - run the same checks CI runs, locally.
#
#   ./tools/self-check.sh          all ten challenges
#   ./tools/self-check.sh 03       just challenge 3
#   ./tools/self-check.sh --deploy deploy first, then score
#
# Environment (all optional):
#   MSSQL_HOST      default localhost
#   MSSQL_PORT      default 11433
#   MSSQL_USER      default sa
#   MSSQL_PASSWORD  default Capstone!Local1
#
# This never fails. It tells you where you are.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

CHALLENGE=""
DO_DEPLOY=0

for arg in "$@"; do
  case "$arg" in
    --deploy) DO_DEPLOY=1 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    [0-9]|[0-9][0-9]) CHALLENGE="$((10#$arg))" ;;
    *) echo "unknown argument: $arg" >&2; exit 2 ;;
  esac
done

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 is required." >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# Is anything listening?
# ---------------------------------------------------------------------------
if ! command -v sqlcmd >/dev/null 2>&1 \
   && ! docker ps --format '{{.Names}}' 2>/dev/null | grep -q '^mfs-mssql$'; then
  cat <<'EOF'
No SQL Server reachable, so every database check will score zero.

Start it with:
    docker compose -f starter/db/docker-compose.yml up -d
    ./starter/db/deploy.sh

EOF
fi

# ---------------------------------------------------------------------------
# Optional deploy, recording the result for the scorecard
# ---------------------------------------------------------------------------
if [ "$DO_DEPLOY" -eq 1 ]; then
  echo "Deploying (pass 1 of 2)..."
  if ./starter/db/deploy.sh >/tmp/mfs-deploy1.log 2>&1; then
    export CAPSTONE_DEPLOY_OK=1
    echo "  pass 1 ok"
  else
    export CAPSTONE_DEPLOY_OK=0
    echo "  pass 1 FAILED - see /tmp/mfs-deploy1.log"
    tail -20 /tmp/mfs-deploy1.log
  fi

  echo "Deploying (pass 2 of 2 - idempotency)..."
  if ./starter/db/deploy.sh >/tmp/mfs-deploy2.log 2>&1; then
    export CAPSTONE_REDEPLOY_OK=1
    echo "  pass 2 ok"
  else
    export CAPSTONE_REDEPLOY_OK=0
    echo "  pass 2 FAILED - your scripts are not re-runnable (NFR-M7)"
    tail -20 /tmp/mfs-deploy2.log
  fi

  if [ -f db/data/generate-volume.sql ]; then
    echo "Running your volume generator..."
    if command -v sqlcmd >/dev/null 2>&1; then
      sqlcmd -S "${MSSQL_HOST:-localhost},${MSSQL_PORT:-11433}" \
             -U "${MSSQL_USER:-sa}" -P "${MSSQL_PASSWORD:-Capstone!Local1}" \
             -C -b -I -d MeridianFS -i db/data/generate-volume.sql >/dev/null 2>&1 \
        && echo "  ok" || echo "  FAILED"
    else
      docker exec -i mfs-mssql /opt/mssql-tools18/bin/sqlcmd \
             -S localhost -U "${MSSQL_USER:-sa}" -P "${MSSQL_PASSWORD:-Capstone!Local1}" \
             -C -b -I -d MeridianFS < db/data/generate-volume.sql >/dev/null 2>&1 \
        && echo "  ok" || echo "  FAILED"
    fi
  fi
  echo
fi

# ---------------------------------------------------------------------------
# Score
# ---------------------------------------------------------------------------
ARGS=(--json scorecard.json)
[ "$DO_DEPLOY" -eq 0 ] && ARGS+=(--no-deploy)
[ -n "$CHALLENGE" ] && ARGS+=(--challenge "$CHALLENGE")

python3 tools/scorecard.py "${ARGS[@]}" | tee scorecard.md

echo
echo "Written: scorecard.md, scorecard.json (both gitignored)"
exit 0
