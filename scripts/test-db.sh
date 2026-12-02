#!/usr/bin/env bash
# Applies the BIGI migrations to a throw-away PostgreSQL database that mimics
# the existing Supabase schema (supabase/tests/stub), then runs the SQL tests.
#
#   PGHOST/PGPORT/PGUSER: a local PostgreSQL 15+ superuser connection
#   (needs the btree_gist and pgcrypto contrib extensions).
#
# Usage: scripts/test-db.sh            # creates and drops database bigi_test
#        KEEP_DB=1 scripts/test-db.sh  # leave the database for inspection
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DB="${BIGI_TEST_DB:-bigi_test}"
PSQL=(psql -X -q -t -v ON_ERROR_STOP=1 --no-psqlrc)

dropdb --if-exists "$DB" >/dev/null
createdb "$DB"
cleanup() { [[ "${KEEP_DB:-0}" == "1" ]] || dropdb --if-exists "$DB"; }
trap cleanup EXIT

echo "→ Supabase stub + existing-schema fixtures"
"${PSQL[@]}" -d "$DB" -c "create extension if not exists pgcrypto" >/dev/null
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/00_supabase_stub.sql"
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/10_fixtures.sql"
"${PSQL[@]}" -d "$DB" -f "$ROOT/supabase/tests/stub/20_test_helpers.sql"

echo "→ Migrations"
for f in "$ROOT"/supabase/migrations/*.sql; do
  echo "   $(basename "$f")"
  "${PSQL[@]}" -d "$DB" -1 -f "$f"
done

echo "→ Tests"
status=0
for f in "$ROOT"/supabase/tests/sql/*.sql; do
  name="$(basename "$f")"
  # every test file runs in its own transaction and is rolled back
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
