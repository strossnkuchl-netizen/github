-- Reservations: availability, capacity, overlap, cancellation, table removal, location scope.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Dipendente');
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

-- Distinct identities: I1 and E1 both display "1"
select tests.ok((select i1 <> e1 from t_ids), 'I1 and E1 are distinct tables');
select tests.eq((select count(*) from public.restaurant_tables where display_number = '1'
                  and location_id = '10000000-0000-0000-0000-000000000001'), 2::bigint, 'two tables numbered 1 at Bistro');
select tests.eq((select count(*) from public.restaurant_tables where code = 'S5'), 0::bigint, 'no S5 at Gigis');

-- Happy path
select tests.ok(public.bigi_create_reservation(
  '10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 4,
  array[(select i1 from t_ids)], 'Marco Rossi') is not null, 'reservation created');

-- Same table, overlapping time → rejected
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '1 hour' from t_ids), 2, array[(select i1 from t_ids)], 'Altro')$$, 'già occupato');
-- Same table, back-to-back (ends exactly when the other starts) → allowed
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '2 hours' from t_ids), 2, array[(select i1 from t_ids)], 'Dopo') is not null, 'back-to-back ok');
-- Capacity: 9 people on one 4-seat table
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), 9, array[(select i2 from t_ids)], 'Gruppo')$$, 'Capienza insufficiente');
-- Table of another location
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), 2, array[(select g4 from t_ids)], 'X')$$, 'non validi');
-- Joined tables
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000002',
  (select tomorrow_2030 from t_ids), 8, array[(select g4 from t_ids), (select s7 from t_ids)], 'Tavolata') is not null, 'joined tables');

-- Availability excludes the booked table
select tests.ok(not exists (select 1 from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), (select tomorrow_2030 + interval '2 hours' from t_ids), 2)
  where table_id = (select i1 from t_ids)), 'I1 not available');
select tests.ok(exists (select 1 from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 from t_ids), (select tomorrow_2030 + interval '2 hours' from t_ids), 2)
  where table_id = (select i2 from t_ids)), 'I2 available');

-- Idempotency
select tests.eq(
  public.bigi_create_reservation('10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 2,
    array[(select e1 from t_ids)], 'Idem', p_idempotency_key => 'k-1'),
  public.bigi_create_reservation('10000000-0000-0000-0000-000000000001', (select tomorrow_2030 from t_ids), 2,
    array[(select e1 from t_ids)], 'Idem', p_idempotency_key => 'k-1'),
  'same idempotency key returns the same reservation');

-- Table with future reservations cannot be deactivated (history preserved)
select tests.throws($$update public.restaurant_tables set active = false where code = 'I1'$$, 'prenotazioni future');
select tests.throws($$delete from public.restaurant_tables where code = 'I2'$$);

-- Cancelling frees the slot
select public.bigi_cancel_reservation((select id from public.reservations where guest_name = 'Marco Rossi'), 'test');
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 - interval '30 minutes' from t_ids), 2, array[(select i1 from t_ids)], 'Sostituto') is not null, 'slot freed');
select tests.ok(exists (select 1 from public.reservation_events e join public.reservations r on r.id = e.reservation_id
  where r.guest_name = 'Marco Rossi' and e.event_type = 'updated'), 'cancellation event logged');

-- Floor status reports VIP / reserved
select tests.ok(exists (select 1 from public.bigi_floor_status('10000000-0000-0000-0000-000000000002', (select tomorrow_2030 from t_ids))
  where code = 'Garten 4' and state = 'reserved' and guest_name = 'Tavolata'), 'floor status shows guest');

-- Employee scoped to Gigis
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.ok(public.bigi_create_reservation('10000000-0000-0000-0000-000000000002',
  (select tomorrow_2030 - interval '3 hours' from t_ids), 2, array[(select g4 from t_ids)], 'Pranzo') is not null, 'employee books own location');
select tests.throws($$select public.bigi_create_reservation('10000000-0000-0000-0000-000000000001',
  (select tomorrow_2030 + interval '5 hours' from t_ids), 2, array[(select i2 from t_ids)], 'No')$$, 'Permesso negato');
select tests.eq((select count(*) from public.reservations where location_id = '10000000-0000-0000-0000-000000000001'), 0::bigint, 'Bistro reservations hidden');
reset role;
