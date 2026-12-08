#!/usr/bin/env bash
# Spielt die BIGI-Migrationen in eine Wegwerf-PostgreSQL-Datenbank ein, die das
# bestehende Supabase-Schema nachbildet (supabase/tests/stub), und führt dann die SQL-Tests aus.
#
#   PGHOST/PGPORT/PGUSER: lokale PostgreSQL-15+-Verbindung als Superuser
#   (benötigt die contrib-Erweiterungen btree_gist und pgcrypto).
#
# Aufruf: scripts/test-db.sh            # legt Datenbank bigi_test an und löscht sie wieder
#         KEEP_DB=1 scripts/test-db.sh  # Datenbank zur Ansicht behalten
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DB="${BIGI_TEST_DB:-bigi_test}"
PSQL=(psql -X -q -t -v ON_ERROR_STOP=1 --no-psqlrc)

dropdb --if-exists "$DB" >/dev/null
createdb "$DB"
cleanup() { [[ "${KEEP_DB:-0}" == "1" ]] || dropdb --if-exists "$DB"; }
trap cleanup EXIT

echo "→ Supabase-Stub + Testdaten des bestehenden Schemas"
"${PSQL[@]}" -d "$DB" -c "create extension if not exists pgcrypto" >/dev/null
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/00_supabase_stub.sql"
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/10_fixtures.sql"
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/20_test_helpers.sql"

echo "→ Migrationen"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "   $(basename "$f")"
  "${PSQL[@]}" -d "$DB" -1 -f "$f"
done

echo "→ Tests"
status=0
for f in "$ROOT"/supabase/tests/sql/*.sql; do
  name="$(basename "$f")"
  # jede Testdatei läuft in einer eigenen Transaktion und wird zurückgerollt
  if out=$("${PSQL[@]}" -d "$DB" -c "begin" -f "$f" -c "rollback" 2>&1); then
    echo "   ✔ $name"
    [[ -n "${VERBOSE:-}" ]] && echo "$out"
  else
    echo "   ✘ $name"
    echo "$out" | sed 's/^/      /'
    status=1
  fi
done
exit $status
