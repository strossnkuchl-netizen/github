-- Security: roles, permissions, RLS, audit immutability.
-- Setup as superuser: employee cards, locations, permissions.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Dipendente'),
  ('40000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-00000000e002', 'Luca', 'Dipendente');
insert into public.employee_locations (employee_id, location_id, is_primary) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', true),
  ('40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', true);
-- Marco has a location-less grant: it must still only apply to his own location.
insert into public.user_permissions (profile_id, permission) values
  ('00000000-0000-0000-0000-00000000e001', 'reservations.manage');

set local role authenticated;

-- Employee
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.eq(public.bigi_is_admin(), false, 'employee is not admin');
select tests.eq(public.bigi_has_location('10000000-0000-0000-0000-000000000002'), true, 'Marco has Gigis');
select tests.eq(public.bigi_has_location('10000000-0000-0000-0000-000000000001'), false, 'Marco does not have Bistro');
select tests.eq(public.bigi_has_permission('reservations.manage', '10000000-0000-0000-0000-000000000002'), true, 'grant on own location');
select tests.eq(public.bigi_has_permission('reservations.manage', '10000000-0000-0000-0000-000000000001'), false, 'grant does not leak to other location');
select tests.eq(public.bigi_has_permission('floor_plan.edit', '10000000-0000-0000-0000-000000000002'), false, 'no implicit permissions');

-- cannot self-promote
select tests.throws($$update public.profiles set role = 'admin' where id = auth.uid()$$, 'Geschäftsleitung');
-- cannot grant himself permissions (RLS: no insert policy → violation)
select tests.throws($$insert into public.user_permissions (profile_id, permission) values (auth.uid(), 'floor_plan.edit')$$);
-- direction-only data is invisible
select tests.eq((select count(*) from public.audit_logs), 0::bigint, 'employee sees no audit');
select tests.eq((select count(*) from public.company_settings), 0::bigint, 'employee sees no settings');
select tests.eq((select count(*) from public.employee_profiles), 1::bigint, 'employee sees only own card');
select tests.eq((select count(*) from public.recipes), 0::bigint, 'employee sees no recipes');
select tests.throws($$select * from public.bigi_validate_staff_plan(gen_random_uuid())$$, 'Permesso negato');
select tests.throws($$select * from public.bigi_recipe_cost(gen_random_uuid())$$, 'Permesso negato');
-- floor plan of his location is readable (reservations.manage), the other one is not
select tests.eq((select count(*) from public.restaurant_tables where location_id = '10000000-0000-0000-0000-000000000002'), 27::bigint, 'Gigis tables visible');
select tests.eq((select count(*) from public.restaurant_tables where location_id = '10000000-0000-0000-0000-000000000001'), 0::bigint, 'Bistro tables hidden');
-- but cannot edit them without floor_plan.edit
do $$ declare n int; begin
  update public.restaurant_tables set seats = 12; get diagnostics n = row_count;
  perform tests.eq(n, 0, 'no floor plan edit');
end $$;

-- Employee without any grant
select tests.login('00000000-0000-0000-0000-00000000e002');
select tests.eq((select count(*) from public.restaurant_tables), 0::bigint, 'Luca has no reservations permission');
select tests.throws($$select * from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001', now(), now() + interval '2 hours', 2)$$, 'Permesso negato');

-- Admin
select tests.login('00000000-0000-0000-0000-00000000a001');
select tests.eq(public.bigi_is_admin(), true, 'admin');
select tests.eq((select count(*) from public.restaurant_tables), 47::bigint, 'admin sees all 47 tables');
update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-00000000e002';
select tests.ok(exists (select 1 from public.audit_logs where entity = 'restaurant_tables'), 'seed is audited');

-- Audit log is append-only even for the owner
reset role;
select tests.throws($$delete from public.audit_logs$$, 'unveränderlich');
select tests.throws($$update public.audit_logs set action = 'x'$$, 'unveränderlich');

-- Anonymous
set local role anon;
select tests.login(null);
select tests.throws($$select count(*) from public.reservations$$, 'permission denied');
select tests.throws($$select count(*) from public.customers$$, 'permission denied');
select tests.throws($$select public.bigi_ai_begin_request('bigi-ai-engine-v2')$$, 'permission denied');
reset role;
