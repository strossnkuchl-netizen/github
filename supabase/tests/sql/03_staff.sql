-- Staff planner: night shifts, overlaps, validation, approval gate, publication, employee view.
insert into public.employee_profiles (id, profile_id, first_name, last_name) values
  ('40000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-00000000e001', 'Marco', 'Rossi');
insert into public.employee_locations (employee_id, location_id) values
  ('40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002');
insert into public.employee_contracts (employee_id, contract_type, weekly_hours, valid_from) values
  ('40000000-0000-0000-0000-000000000001', 'full_time', 40, '2026-01-01');

set local role authenticated;
select tests.login('00000000-0000-0000-0000-00000000a001');

insert into public.weekly_staff_plans (id, location_id, week_start) values
  ('50000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002', '2026-12-07');
insert into public.weekly_staff_plan_targets (plan_id, employee_id, target_hours, rest_dates) values
  ('50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', 40, '{2026-12-07,2026-12-08}');

-- Week start must be a Monday
select tests.throws($$insert into public.weekly_staff_plans (location_id, week_start) values ('10000000-0000-0000-0000-000000000002', '2026-12-08')$$, 'check');

-- Wed–Sun 18:00 → 02:00 (crosses midnight) = 8h gross, with a 30' unpaid break
insert into public.employee_shifts (plan_id, employee_id, location_id, work_date, starts_at, ends_at, role)
select '50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002',
       d::date, (d::date + time '18:00') at time zone 'Europe/Rome', (d::date + 1 + time '02:00') at time zone 'Europe/Rome', 'sala'
  from generate_series(date '2026-12-09', date '2026-12-13', interval '1 day') d;
insert into public.employee_shift_breaks (shift_id, starts_at, ends_at)
select id, starts_at + interval '3 hours', starts_at + interval '3 hours 30 minutes' from public.employee_shifts;

select tests.eq((select min(net_minutes) from public.employee_shifts), 450, 'net minutes = 8h - 30min');

-- Overlapping shift for the same person in the same plan → constraint
select tests.throws($$insert into public.employee_shifts (plan_id, employee_id, location_id, work_date, starts_at, ends_at)
  values ('50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002',
          '2026-12-09', '2026-12-09 20:00+01', '2026-12-09 23:00+01')$$, 'no_overlap');
-- Break outside the shift
select tests.throws($$insert into public.employee_shift_breaks (shift_id, starts_at, ends_at)
  select id, starts_at - interval '1 hour', starts_at from public.employee_shifts limit 1$$, 'compresa');

-- 5 × 7.5h = 37.5h vs target 40 → warning only
select tests.ok(exists (select 1 from public.bigi_validate_staff_plan('50000000-0000-0000-0000-000000000001')
  where code = 'weekly_hours' and severity = 'warning'), 'weekly hours warning');
select tests.eq((select count(*) from public.bigi_validate_staff_plan('50000000-0000-0000-0000-000000000001')
  where severity = 'error'), 0::bigint, 'no blocking errors yet');

-- Split shift on Monday (requested rest day) + insufficient rest on Tuesday morning
insert into public.employee_shifts (plan_id, employee_id, location_id, work_date, starts_at, ends_at) values
  ('50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002',
   '2026-12-07', '2026-12-07 11:00+01', '2026-12-07 15:00+01'),
  ('50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002',
   '2026-12-07', '2026-12-07 18:00+01', '2026-12-07 23:30+01'),
  ('50000000-0000-0000-0000-000000000001', '40000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000002',
   '2026-12-08', '2026-12-08 07:00+01', '2026-12-08 11:00+01');

create temporary table v as select * from public.bigi_validate_staff_plan('50000000-0000-0000-0000-000000000001');
select tests.ok(exists (select 1 from v where code = 'rest_day' and work_date = '2026-12-07'), 'rest day violation');
select tests.ok(exists (select 1 from v where code = 'min_rest' and work_date = '2026-12-08'), 'min rest 11h violation');
select tests.ok(not exists (select 1 from v where code = 'min_rest' and work_date = '2026-12-07'), 'split shift same day is not a rest violation');
select tests.ok(exists (select 1 from v where code = 'rest_days'), '7 worked days violates weekly rest');

-- Approval blocked while errors exist; direct status update is blocked too
select tests.throws($$select public.bigi_set_staff_plan_status_rpc('50000000-0000-0000-0000-000000000001', 'approved')$$, 'errori bloccanti');
select tests.throws($$update public.weekly_staff_plans set status = 'published' where id = '50000000-0000-0000-0000-000000000001'$$, 'bigi_set_staff_plan_status');

-- Fix: remove Monday/Tuesday shifts → approve → publish
delete from public.employee_shifts where work_date in ('2026-12-07', '2026-12-08');
select public.bigi_set_staff_plan_status_rpc('50000000-0000-0000-0000-000000000001', 'approved');
-- editing an approved plan sends it back to draft
update public.employee_shifts set role = 'bar' where work_date = '2026-12-09';
select tests.eq((select status from public.weekly_staff_plans where id = '50000000-0000-0000-0000-000000000001'), 'draft', 'edit resets approval');
select public.bigi_set_staff_plan_status_rpc('50000000-0000-0000-0000-000000000001', 'approved');
select public.bigi_set_staff_plan_status_rpc('50000000-0000-0000-0000-000000000001', 'published');
select tests.throws($$update public.employee_shifts set role = 'x' where work_date = '2026-12-09'$$, 'nuova versione');

-- New version is an editable copy
create temporary table c as select public.bigi_clone_staff_plan('50000000-0000-0000-0000-000000000001') as id;
select tests.eq((select count(*) from public.employee_shifts where plan_id = (select id from c)), 5::bigint, 'clone copies shifts');
select tests.eq((select version from public.weekly_staff_plans where id = (select id from c)), 2, 'clone is version 2');
select tests.eq((select sum(net_minutes) from public.employee_shifts where plan_id = (select id from c)), 2250::bigint, 'clone keeps breaks');

-- Employee: needs shifts.view_own, then sees only published own shifts
select tests.login('00000000-0000-0000-0000-00000000e001');
select tests.throws($$select * from public.bigi_my_shifts('2026-12-07', '2026-12-13')$$, 'Permesso negato');
select tests.eq((select count(*) from public.employee_shifts), 0::bigint, 'employee cannot read shift tables');
reset role;
insert into public.user_permissions (profile_id, permission) values ('00000000-0000-0000-0000-00000000e001', 'shifts.view_own');
set local role authenticated;
select tests.eq((select count(*) from public.bigi_my_shifts('2026-12-07', '2026-12-13')), 5::bigint, 'own published shifts');
reset role;
