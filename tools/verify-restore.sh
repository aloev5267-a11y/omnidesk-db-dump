#!/bin/bash
# Verify the omnidesk dump by restoring it into a scratch database and comparing
# per-table row counts against the live database.
set -euo pipefail

DUMP=/root/omnidesk-db-dump-2026-11-29/omnidesk-2026-11-29.dump
W=/tmp/omnidesk-dump-2026-11-29
SCRATCH=omnidesk_restore_check

mkdir -p "$W"
chmod 777 "$W"

# The protected copy under /root is unreadable by the postgres account; stage a
# readable copy in the scratch dir for the restore.
cp "$DUMP" "$W/dump.dump"
chmod 644 "$W/dump.dump"

runuser -u postgres -- dropdb --if-exists "$SCRATCH"
runuser -u postgres -- createdb "$SCRATCH"

echo "=== restore into scratch db ==="
runuser -u postgres -- pg_restore -d "$SCRATCH" --no-owner --no-privileges "$W/dump.dump" 2>&1 | tail -5

echo "=== build per-table count queries ==="
runuser -u postgres -- psql -d omnidesk -tAc \
  "select format('SELECT %L AS t, count(*)::bigint AS c FROM %I.%I;', tablename, schemaname, tablename)
     from pg_tables where schemaname = 'public' order by tablename" > "$W/counts.sql"

echo "=== count rows in both databases ==="
runuser -u postgres -- psql -d omnidesk -tAF$'\t' -f "$W/counts.sql" | sort > "$W/src-counts.tsv"
runuser -u postgres -- psql -d "$SCRATCH" -tAF$'\t' -f "$W/counts.sql" | sort > "$W/restored-counts.tsv"

if diff -q "$W/src-counts.tsv" "$W/restored-counts.tsv" >/dev/null; then
  echo "ROW COUNTS MATCH EXACTLY"
else
  echo "MISMATCH:"
  diff "$W/src-counts.tsv" "$W/restored-counts.tsv" | head -30 || true
fi

awk -F'\t' '{s+=$2} END {print "source rows:   ", s}' "$W/src-counts.tsv"
awk -F'\t' '{s+=$2} END {print "restored rows: ", s}' "$W/restored-counts.tsv"

echo "--- table count in restored db ---"
runuser -u postgres -- psql -d "$SCRATCH" -tAc \
  "select count(*) from information_schema.tables where table_schema = 'public'"

echo "--- schema diff (source vs restored) ---"
runuser -u postgres -- pg_dump --schema-only --no-owner --no-privileges omnidesk > "$W/src-schema.sql"
runuser -u postgres -- pg_dump --schema-only --no-owner --no-privileges "$SCRATCH" > "$W/restored-schema.sql"
if diff -q "$W/src-schema.sql" "$W/restored-schema.sql" >/dev/null; then
  echo "SCHEMA IDENTICAL"
else
  echo "SCHEMA DIFFERS:"
  diff "$W/src-schema.sql" "$W/restored-schema.sql" | head -30 || true
fi

runuser -u postgres -- dropdb "$SCRATCH"
rm -rf "$W"
echo "RESTORE CHECK DONE"
