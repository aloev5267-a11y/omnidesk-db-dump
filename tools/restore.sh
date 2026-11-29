#!/bin/bash
# Restore the Omnidesk database dump into a PostgreSQL instance.
#
#   ./tools/restore.sh                       # restore into a local "omnidesk" database
#   TARGET_DB=my_db ./tools/restore.sh      # restore into another database name
#   DUMP=data/omnidesk-2026-11-29.sql ./tools/restore.sh   # restore from plain SQL
#
# Requires: PostgreSQL client tools (pg_restore / psql) and a superuser role.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"

DUMP="${DUMP:-$ROOT/data/omnidesk-2026-11-29.dump}"
TARGET_DB="${TARGET_DB:-omnidesk}"
PGHOST="${PGHOST:-/var/run/postgresql}"
PGUSER="${PGUSER:-postgres}"

export PGHOST PGUSER

echo "==> dump:    $DUMP"
echo "==> target:  $TARGET_DB"

if [ ! -f "$DUMP" ]; then
  echo "dump file not found: $DUMP" >&2
  exit 1
fi

echo "==> creating database $TARGET_DB (if it does not exist)"
psql -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname = '$TARGET_DB'" | grep -q 1 \
  || createdb "$TARGET_DB"

case "$DUMP" in
  *.sql)
    echo "==> restoring from plain SQL"
    psql -d "$TARGET_DB" -v ON_ERROR_STOP=1 -f "$DUMP"
    ;;
  *)
    echo "==> restoring from custom-format archive"
    pg_restore -d "$TARGET_DB" --no-owner --no-privileges --exit-on-error "$DUMP"
    ;;
esac

echo "==> verifying"
psql -d "$TARGET_DB" -tAc \
  "SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public'" \
  | sed 's/^/    tables: /'

echo "==> done"
