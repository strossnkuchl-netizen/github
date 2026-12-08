-- Sicherheit: Rollen, Berechtigungen, RLS, Unveränderlichkeit des Audit-Logs.
-- Vorbereitung als Superuser: Personalkarten, Standorte, Berechtigungen.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Mitarbeiter'),
  ('40000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-00000000e002', 'Luca', 'Mitarbeiter');
insert into public.employee_locations (employee_id, location_id, is_primary) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', true),
  ('40000000-0000-0000-0000-000000000002', '10000000-0000-0000-0000-000000000001', true);
-- Marco hat eine Berechtigung ohne Standort: Sie darf trotzdem nur für den eigenen Standort gelten.
insert into public.user_permissions (profile_id, permission) values
  ('00000000-0000-0000-0000-00000000e001', 'reservations.manage');

set local role authenticated;

-- Mitarbeitende
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.eq(public.bigi_is_admin(), false, 'Mitarbeiter ist kein Admin');
select tests.eq(public.bigi_has_location('10000000-0000-0000-0000-000000000002'), true, 'Marco hat Gigis');
select tests.eq(public.bigi_has_location('10000000-0000-0000-0000-000000000001'), false, 'Marco hat kein Bistro');
select tests.eq(public.bigi_has_permission('reservations.manage', '10000000-0000-0000-0000-000000000002'), true, 'Berechtigung am eigenen Standort');
select tests.eq(public.bigi_has_permission('reservations.manage', '10000000-0000-0000-0000-000000000001'), false, 'Berechtigung gilt nicht für andere Standorte');
select tests.eq(public.bigi_has_permission('floor_plan.edit', '10000000-0000-0000-0000-000000000002'), false, 'keine impliziten Berechtigungen');

-- kann sich nicht selbst befördern
select tests.throws($$update public.profiles set role = 'admin' where id = auth.uid()$$, 'Geschäftsleitung');
-- kann sich keine Berechtigungen geben (RLS: keine Insert-Policy → Verstoß)
select tests.throws($$insert into public.user_permissions (profile_id, permission) values (auth.uid(), 'floor_plan.edit')$$);
-- Daten der Geschäftsleitung sind unsichtbar
select tests.eq((select count(*) from public.audit_logs), 0::bigint, 'Mitarbeiter sieht kein Audit-Log');
select tests.eq((select count(*) from public.company_settings), 0::bigint, 'Mitarbeiter sieht keine Einstellungen');
select tests.eq((select count(*) from public.employee_profiles), 1::bigint, 'Mitarbeiter sieht nur die eigene Karte');
select tests.eq((select count(*) from public.recipes), 0::bigint, 'Mitarbeiter sieht keine Rezepte');
select tests.throws($$select * from public.bigi_validate_staff_plan(gen_random_uuid())$$, 'Zugriff verweigert');
select tests.throws($$select * from public.bigi_recipe_cost(gen_random_uuid())$$, 'Zugriff verweigert');
-- Tischplan des eigenen Standorts ist lesbar (reservations.manage), der andere nicht
select tests.eq((select count(*) from public.restaurant_tables where location_id = '10000000-0000-0000-0000-000000000002'), 27::bigint, 'Gigis-Tische sichtbar');
select tests.eq((select count(*) from public.restaurant_tables where location_id = '10000000-0000-0000-0000-000000000001'), 0::bigint, 'Bistro-Tische verborgen');
-- aber ohne floor_plan.edit nicht bearbeitbar
do $$ declare n int; begin
  update public.restaurant_tables set seats = 12; get diagnostics n = row_count;
  perform tests.eq(n, 0, 'keine Tischplan-Bearbeitung');
end $$;

-- Mitarbeitender ohne jede Berechtigung
select tests.login('00000000-0000-0000-0000-00000000e002');
select tests.eq((select count(*) from public.restaurant_tables), 0::bigint, 'Luca hat keine Reservierungsberechtigung');
select tests.throws($$select * from public.bigi_find_available_tables('10000000-0000-0000-0000-000000000001', now(), now() + interval '2 hours', 2)$$, 'Zugriff verweigert');

-- Admin
select tests.login('00000000-0000-0000-0000-00000000a001');
select tests.eq(public.bigi_is_admin(), true, 'admin');
select tests.eq((select count(*) from public.restaurant_tables), 47::bigint, 'Admin sieht alle 47 Tische');
update public.profiles set role = 'admin' where id = '00000000-0000-0000-0000-00000000e002';
select tests.ok(exists (select 1 from public.audit_logs where entity = 'restaurant_tables'), 'Seed wird protokolliert');

-- Audit-Log ist auch für den Eigentümer nur anhängbar
reset role;
select tests.throws($$delete from public.audit_logs$$, 'unveränderlich');
select tests.throws($$update public.audit_logs set action = 'x'$$, 'unveränderlich');

-- Anonym
set local role anon;
select tests.login(null);
select tests.throws($$select count(*) from public.reservations$$, 'permission denied');
select tests.throws($$select count(*) from public.customers$$, 'permission denied');
select tests.throws($$select public.bigi_ai_begin_request('bigi-ai-engine-v2')$$, 'permission denied');
reset role;
