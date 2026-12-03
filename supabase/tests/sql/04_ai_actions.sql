-- AI action engine: propose → approve → execute once, permissions, audit origin, rate limit.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Dipendente');
insert into public.employee_locations (employee_id, location_id) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002');
insert into public.customers (id, first_name, last_name) values
  ('60000000-0000-0000-0000-000000000001', 'Marco', 'Rossi');

set local role authenticated;
select tests.login('00000000-0000-0000-0000-00000000a001');

-- "BIGI, ricordati che Marco preferisce Garten 4 e, quando piove, S7."
create temporary table p as select
  public.bigi_propose_action('upsert_customer_table_preference', 'Marco Rossi preferisce Garten 4',
    jsonb_build_object('customer_id', '60000000-0000-0000-0000-000000000001',
                       'table_id', (select id from public.restaurant_tables where code = 'Garten 4'))) as pref1,
  public.bigi_propose_action('upsert_customer_table_preference', 'Con pioggia: S7',
    jsonb_build_object('customer_id', '60000000-0000-0000-0000-000000000001', 'condition', 'rain',
                       'table_id', (select id from public.restaurant_tables where code = 'S7'))) as pref2,
  public.bigi_propose_action('create_reservation', 'Marco Rossi domani 20:30 per 4',
    jsonb_build_object('location_id', '10000000-0000-0000-0000-000000000002',
                       'customer_id', '60000000-0000-0000-0000-000000000001', 'guest_name', 'Marco Rossi',
                       'party_size', 4, 'starts_at', now() + interval '1 day',
                       'table_ids', jsonb_build_array((select id from public.restaurant_tables where code = 'Garten 4'))),
    '10000000-0000-0000-0000-000000000002') as res;

-- Nothing is written before approval
select tests.eq((select count(*) from public.customer_table_preferences), 0::bigint, 'no write before approval');

select tests.eq(public.bigi_decide_action((select pref1 from p), 'approved') ->> 'status', 'executed', 'pref1 executed');
select tests.eq(public.bigi_decide_action((select pref2 from p), 'approved') ->> 'status', 'executed', 'pref2 executed');
select tests.eq((select count(*) from public.customer_table_preferences where active and source = 'explicit'), 2::bigint, 'two explicit prefs');
select tests.eq(public.bigi_decide_action((select res from p), 'approved') ->> 'status', 'executed', 'reservation executed');
select tests.throws($$select public.bigi_decide_action((select res from p), 'approved')$$, 'già gestita');
select tests.eq((select source from public.reservations where guest_name = 'Marco Rossi'), 'ai', 'reservation source ai');

reset role;
select tests.ok(exists (select 1 from public.audit_logs where entity = 'reservations' and origin = 'ai'
                         and ai_proposal_id is not null), 'audit marks AI origin');
set local role authenticated;

-- A failing action leaves nothing behind and is marked failed
select tests.eq(public.bigi_decide_action(public.bigi_propose_action('create_reservation', 'Conflitto',
    jsonb_build_object('location_id', '10000000-0000-0000-0000-000000000002', 'guest_name', 'Doppio',
                       'party_size', 2, 'starts_at', now() + interval '1 day',
                       'table_ids', jsonb_build_array((select id from public.restaurant_tables where code = 'Garten 4'))),
    '10000000-0000-0000-0000-000000000002'), 'approved') ->> 'status', 'failed', 'conflict → failed');
select tests.eq((select count(*) from public.reservations where guest_name = 'Doppio'), 0::bigint, 'failed action rolled back');

-- AI staff plan proposal returns validation
select tests.ok(jsonb_array_length(public.bigi_decide_action(public.bigi_propose_action('staff_plan', 'Plan settimana',
    jsonb_build_object('location_id', '10000000-0000-0000-0000-000000000002', 'week_start', '2026-12-07',
      'targets', jsonb_build_array(jsonb_build_object('employee_id', '40000000-0000-0000-0000-000000000001', 'target_hours', 40)),
      'shifts', jsonb_build_array(jsonb_build_object('employee_id', '40000000-0000-0000-0000-000000000001',
         'location_id', '10000000-0000-0000-0000-000000000002', 'work_date', '2026-12-09',
         'starts_at', '2026-12-09T10:00:00+01:00', 'ends_at', '2026-12-09T18:00:00+01:00')))),
  'approved') -> 'result' -> 'validation') >= 1, 'staff plan proposal validated');

-- Employee: cannot propose direction-only actions, cannot approve others' proposals
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.throws($$select public.bigi_propose_action('staff_plan', 'x', '{}'::jsonb)$$, 'riservata');
select tests.throws($$select public.bigi_propose_action('create_reservation', 'x', '{}'::jsonb, '10000000-0000-0000-0000-000000000002')$$, 'Permesso negato');
select tests.throws($$select public.bigi_decide_action((select pref1 from p), 'approved')$$, 'non trovata');
select tests.eq((select count(*) from public.ai_action_proposals), 0::bigint, 'employee sees no foreign proposals');

-- Rate limit
reset role;
update public.company_settings set value = '2' where key = 'ai.max_requests_per_minute';
set local role authenticated;
select tests.ok(public.bigi_ai_begin_request('bigi-ai-engine-v2') is not null, 'request 1');
select tests.ok(public.bigi_ai_begin_request('bigi-ai-engine-v2') is not null, 'request 2');
select tests.ok(public.bigi_ai_begin_request('bigi-ai-engine-v2') is null, 'request 3 rate limited');
reset role;
