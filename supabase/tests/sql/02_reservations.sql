-- Reservierungen: Verfügbarkeit, Kapazität, Überschneidung, Stornierung, Tischentfernung, Standortbezug.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Mitarbeiter');
insert into public.employee_locations (employee_id, location_id) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002');
insert into public.user_permissions (profile_id, permission, location_id) values
  ('00000000-0000-0000-0000-00000000e001', 'reservations.manage', '10000000-0000-0000-0000-000000000002');

set local role authenticated;
select tests.login('00000000-0000-0000-0000-00000000a001');

create temporary table t_ids as
select (select id from public.restaurant_tables where code = 'I1') as i1,
       (select id from public.restaurant_tables where code = 'I2') as i2,
       (select id from public.restaurant_tables where code = 'E1') as e1,
       (select id from public.restaurant_tables where code = 'Garten 4') as g4,
       (select id from public.restaurant_tables where code = 'S7') as s7,
       (date_trunc('day', now() at time zone 'Europe/Rome') + interval '1 day 20 hours 30 minutes') at time zone 'Europe/Rome' as tomorrow_2030;

-- Eindeutige Identitäten: I1 und E1 zeigen beide „1“
select tests.ok((select i1 <> e1 from t_ids), 'I1 und E1 sind verschiedene Tische');
select tests.eq((select count(*) from public.restaurant_tables where display_number = '1'
                  and location_id = '10000000-0000-0000-0000-000000000001'), 2::bigint, 'zwei Tische mit Nummer 1 im Bistro');
select tests.eq((select count(*) from public.restaurant_tables where code = 'S5'), 0::bigint, 'kein S5 bei Gigis');

-- Normalfall
select tests.ok(public.bigi_create_reservation(
  '10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 4,
  array[(select i1 from t_ids)], 'Marco Rossi') is not null, 'Reservierung angelegt');

-- Gleicher Tisch, überlappende Zeit → abgelehnt
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '1 hour' from t_ids), 2, array[(select i1 from t_ids)], 'Andere')$$, 'bereits belegt');
-- Gleicher Tisch, direkt hintereinander (endet genau, wenn die andere beginnt) → erlaubt
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '2 hours' from t_ids), 2, array[(select i1 from t_ids)], 'Danach') is not null, 'direkt hintereinander ok');
-- Kapazität: 9 Personen an einem Vierertisch
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), 9, array[(select i2 from t_ids)], 'Gruppe')$$, 'Zu wenig Plätze');
-- Tisch eines anderen Standorts
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), 2, array[(select g4 from t_ids)], 'X')$$, 'Ungültige Tische');
-- Zusammengestellte Tische
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000002',
  (select tomorrow_2030 from t_ids), 8, array[(select g4 from t_ids), (select s7 from t_ids)], 'Tafelrunde') is not null, 'zusammengestellte Tische');

-- Verfügbarkeit schließt den gebuchten Tisch aus
select tests.ok(not exists (select 1 from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), (select tomorrow_2030 + interval '2 hours' from t_ids), 2)
  where table_id = (select i1 from t_ids)), 'I1 nicht verfügbar');
select tests.ok(exists (select 1 from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), (select tomorrow_2030 + interval '2 hours' from t_ids), 2)
  where table_id = (select i2 from t_ids)), 'I2 verfügbar');

-- Idempotenz
select tests.eq(
  public.bigi_create_reservation('10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 2,
    array[(select e1 from t_ids)], 'Idem', p_idempotency_key => 'k-1'),
  public.bigi_create_reservation('10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 2,
    array[(select e1 from t_ids)], 'Idem', p_idempotency_key => 'k-1'),
  'gleicher Idempotenzschlüssel liefert dieselbe Reservierung');

-- Tisch mit künftigen Reservierungen kann nicht deaktiviert werden (Historie bleibt erhalten)
select tests.throws($$update public.restaurant_tables set active = false where code = 'I1'$$, 'künftige Reservierungen');
select tests.throws($$delete from public.restaurant_tables where code = 'I2'$$);

-- Stornierung gibt den Zeitraum frei
select public.bigi_cancel_reservation((select id from public.reservations where guest_name = 'Marco Rossi'), 'test');
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 - interval '30 minutes' from t_ids), 2, array[(select i1 from t_ids)], 'Ersatz') is not null, 'Zeitraum freigegeben');
select tests.ok(exists (select 1 from public.reservation_events e join public.reservations r on r.id = e.reservation_id
  where r.guest_name = 'Marco Rossi' and e.event_type = 'updated'), 'Stornierungsereignis protokolliert');

-- Saalstatus zeigt VIP / reserviert
select tests.ok(exists (select 1 from public.bigi_floor_status('10000000-0000-0000-0000-000000000002', (select tomorrow_2030 from t_ids))
  where code = 'Garten 4' and state = 'reserved' and guest_name = 'Tafelrunde'), 'Saalstatus zeigt Gast');

-- Mitarbeitender auf Gigis beschränkt
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000002',
  (select tomorrow_2030 - interval '3 hours' from t_ids), 2, array[(select g4 from t_ids)], 'Mittagessen') is not null, 'Mitarbeiter bucht am eigenen Standort');
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '5 hours' from t_ids), 2, array[(select i2 from t_ids)], 'Nein')$$, 'Zugriff verweigert');
select tests.eq((select count(*) from public.reservations where location_id = '10000000-0000-0000-0000-000000000001'), 0::bigint, 'Bistro-Reservierungen verborgen');
reset role;
