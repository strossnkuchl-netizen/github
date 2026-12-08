#!/usr/bin/env bash
# Nebenläufigkeitsprüfung: N parallele Sitzungen versuchen, DENSELBEN Tisch zur SELBEN
# Zeit über bigi_create_reservation zu buchen. Genau eine darf erfolgreich sein.
# Benötigt eine Datenbank, vorbereitet mit: KEEP_DB=1 scripts/test-db.sh
set -euo pipefail
DB="${BIGI_TEST_DB:-bigi_test}"
N="${N:-12}"
TABLE=$(psql -X -At -d "$DB" -c "select id from restaurant_tables where code = 'I3'")
START="$(date -u -d '+3 days' +%F)T19:00:00Z"
psql -X -q -d "$DB" -c "delete from reservations where guest_name like 'race-%'" >/dev/null

for i in $(seq 1 "$N"); do
  psql -X -At -d "$DB" >/dev/null 2>&1 <<SQL &
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000a001', false);
select bigi_create_reservation('10000000-0000-0000-0000-000000000001', '$START', 2, array['$TABLE'::uuid], 'race-$i');
SQL
done
wait
OK=$(psql -X -At -d "$DB" -c "select count(*) from reservations where guest_name like 'race-%'")
psql -X -q -d "$DB" -c "delete from reservations where guest_name like 'race-%'" >/dev/null
if [[ "$OK" == "1" ]]; then echo "✔ Nebenläufigkeit: 1 von $N parallelen Buchungen erfolgreich"; else echo "✘ Nebenläufigkeit: $OK von $N erfolgreich"; exit 1; fi
