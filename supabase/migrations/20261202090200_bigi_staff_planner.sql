-- =============================================================================
-- BIGI — Migration 03: Schichtplaner (nur Geschäftsleitung)
--
-- * Schichten sind timestamptz-Bereiche → Nachtschichten über Mitternacht sind natürlich.
-- * work_date ist der lokale (Europe/Rome) Geschäftstag, zu dem die Schicht gehört.
-- * Mehrere Schichten pro Tag (geteilte Dienste) sind erlaubt; Überschneidungen nicht.
-- * bigi_validate_staff_plan() ist die deterministische Prüfung: Die KI darf einen
--   Plan VORSCHLAGEN, die Freigabe erfordert aber null blockierende Fehler.
-- * Mitarbeitende sehen nur ihre eigenen Schichten VERÖFFENTLICHTER Pläne, über
--   bigi_my_shifts() und nur mit der Berechtigung 'shifts.view_own'.
-- =============================================================================

create table public.employee_contracts (
  id                  uuid primary key default gen_random_uuid(),
  employee_id         uuid not null references public.employee_profiles (id) on delete cascade,
  contract_type       text not null check (contract_type in ('full_time', 'part_time', 'apprentice', 'seasonal', 'on_call', 'intern', 'other')),
  ccnl                text,                                  -- anzuwendender Tarifvertrag
  level               text,
  weekly_hours        numeric(5,2) not null check (weekly_hours between 0 and 60),
  daily_hours         numeric(4,2) check (daily_hours between 0 and 13),
  max_daily_hours     numeric(4,2) check (max_daily_hours between 0 and 13),
  min_rest_hours      numeric(4,2) check (min_rest_hours between 0 and 24),
  rest_days_per_week  smallint check (rest_days_per_week between 0 and 7),
  valid_from          date not null,
  valid_to            date,
  notes               text,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  created_by          uuid,
  updated_by          uuid,
  check (valid_to is null or valid_to >= valid_from),
  constraint employee_contracts_no_overlap
    exclude using gist (employee_id with =, daterange(valid_from, coalesce(valid_to, 'infinity'::date), '[]') with &&)
);

create table public.employee_availability (
  id           uuid primary key default gen_random_uuid(),
  employee_id  uuid not null references public.employee_profiles (id) on delete cascade,
  weekday      smallint check (weekday between 1 and 7),   -- ISO: 1 = Montag (wiederkehrend)
  on_date      date,                                     -- oder ein bestimmtes Datum
  start_time   time,                                     -- null = ganzer Tag
  end_time     time,
  kind         text not null check (kind in ('available', 'unavailable', 'preferred_off')),
  valid_from   date,
  valid_to     date,
  note         text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid,
  check ((weekday is null) <> (on_date is null)),
  check ((start_time is null) = (end_time is null))
);
create index employee_availability_employee_idx on public.employee_availability (employee_id);

create table public.employee_absences (
  id           uuid primary key default gen_random_uuid(),
  employee_id  uuid not null references public.employee_profiles (id) on delete cascade,
  kind         text not null check (kind in ('urlaub', 'krankheit', 'freistellung', 'ruhetag', 'schulung', 'sonstiges')),
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  status       text not null default 'approved' check (status in ('requested', 'approved', 'rejected', 'cancelled')),
  note         text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid,
  check (ends_at > starts_at)
);
create index employee_absences_employee_idx on public.employee_absences using gist (employee_id, tstzrange(starts_at, ends_at));

create table public.weekly_staff_plans (
  id            uuid primary key default gen_random_uuid(),
  location_id   uuid references public.locations (id) on delete restrict,   -- null = beide Standorte
  week_start    date not null check (extract(isodow from week_start) = 1),
  version       integer not null default 1 check (version >= 1),
  status        text not null default 'draft' check (status in ('draft', 'proposed', 'approved', 'published', 'archived')),
  source        text not null default 'manual' check (source in ('manual', 'ai', 'copy')),
  based_on      uuid references public.weekly_staff_plans (id) on delete set null,
  notes         text,
  approved_by   uuid,
  approved_at   timestamptz,
  published_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid
);
create unique index weekly_staff_plans_version_uq
  on public.weekly_staff_plans (coalesce(location_id, '00000000-0000-0000-0000-000000000000'::uuid), week_start, version);
create unique index weekly_staff_plans_one_published
  on public.weekly_staff_plans (coalesce(location_id, '00000000-0000-0000-0000-000000000000'::uuid), week_start)
  where status = 'published';

-- Vorgaben pro Plan: „Marco 40 Stunden, Ruhetag Montag und Dienstag“.
create table public.weekly_staff_plan_targets (
  id            uuid primary key default gen_random_uuid(),
  plan_id       uuid not null references public.weekly_staff_plans (id) on delete cascade,
  employee_id   uuid not null references public.employee_profiles (id) on delete cascade,
  target_hours  numeric(5,2) check (target_hours between 0 and 80),
  daily_hours   numeric(4,2) check (daily_hours between 0 and 13),
  rest_dates    date[] not null default '{}',
  note          text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid,
  unique (plan_id, employee_id)
);

create table public.employee_shifts (
  id            uuid primary key default gen_random_uuid(),
  plan_id       uuid not null references public.weekly_staff_plans (id) on delete cascade,
  employee_id   uuid not null references public.employee_profiles (id) on delete restrict,
  location_id   uuid not null references public.locations (id) on delete restrict,
  work_date     date not null,
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  role          text,
  status        text not null default 'planned' check (status in ('planned', 'confirmed', 'worked', 'cancelled', 'swapped')),
  is_overtime   boolean not null default false,
  replaces_shift_id uuid references public.employee_shifts (id) on delete set null,
  net_minutes   integer not null default 0,
  notes         text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid,
  check (ends_at > starts_at),
  check (ends_at - starts_at <= interval '16 hours'),
  -- work_date muss der lokale Tag des Schichtbeginns sein (oder der Vortag bei sehr frühem Beginn)
  check (work_date between ((starts_at at time zone 'Europe/Rome')::date - 1) and (starts_at at time zone 'Europe/Rome')::date),
  constraint employee_shifts_no_overlap_in_plan
    exclude using gist (plan_id with =, employee_id with =, tstzrange(starts_at, ends_at, '[)') with &&)
    where (status not in ('cancelled', 'swapped'))
);
create index employee_shifts_plan_idx on public.employee_shifts (plan_id, employee_id, starts_at);
create index employee_shifts_employee_idx on public.employee_shifts (employee_id, starts_at);

create table public.employee_shift_breaks (
  id          uuid primary key default gen_random_uuid(),
  shift_id    uuid not null references public.employee_shifts (id) on delete cascade,
  starts_at   timestamptz not null,
  ends_at     timestamptz not null,
  paid        boolean not null default false,
  created_at  timestamptz not null default now(),
  check (ends_at > starts_at),
  constraint employee_shift_breaks_no_overlap
    exclude using gist (shift_id with =, tstzrange(starts_at, ends_at, '[)') with &&)
);

-- -----------------------------------------------------------------------------
-- Netto-Minuten: Schichtlänge minus unbezahlte Pausen. Pausen müssen in der Schicht liegen.
-- -----------------------------------------------------------------------------
create or replace function public.bigi_recompute_shift_minutes(p_shift_id uuid)
returns void
language sql security definer
set search_path = public, pg_temp
as $$
  -- Leer-Update: Der BEFORE-Trigger berechnet net_minutes aus den Pausen neu
  update public.employee_shifts set updated_at = now() where id = p_shift_id;
$$;

create or replace function public.bigi_shift_breaks_check()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  s public.employee_shifts;
begin
  if tg_op in ('INSERT', 'UPDATE') then
    select * into s from public.employee_shifts where id = new.shift_id;
    if new.starts_at < s.starts_at or new.ends_at > s.ends_at then
      raise exception 'Die Pause muss innerhalb der Schicht liegen' using errcode = '23514';
    end if;
  end if;
  return coalesce(new, old);
end;
$$;
create trigger employee_shift_breaks_check before insert or update on public.employee_shift_breaks
  for each row execute function public.bigi_shift_breaks_check();

create or replace function public.bigi_shift_breaks_after()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  perform public.bigi_recompute_shift_minutes(coalesce(new.shift_id, old.shift_id));
  return null;
end;
$$;
create trigger employee_shift_breaks_after after insert or update or delete on public.employee_shift_breaks
  for each row execute function public.bigi_shift_breaks_after();

create or replace function public.bigi_shift_before()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  v_status text;
begin
  select status into v_status from public.weekly_staff_plans where id = new.plan_id;
  if v_status in ('published', 'archived') and current_setting('bigi.allow_published_edit', true) is distinct from 'on' then
    raise exception 'Der Plan ist %: zum Ändern eine neue Version anlegen', v_status using errcode = '23514';
  end if;
  new.net_minutes := (extract(epoch from new.ends_at - new.starts_at) / 60)::int
                     - coalesce((select (sum(extract(epoch from b.ends_at - b.starts_at)) / 60)::int
                                   from public.employee_shift_breaks b
                                  where b.shift_id = new.id and not b.paid), 0);
  return new;
end;
$$;
create trigger employee_shifts_before before insert or update on public.employee_shifts
  for each row execute function public.bigi_shift_before();

create or replace function public.bigi_shift_after()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  -- Jede Änderung an einem freigegebenen Plan setzt ihn auf Entwurf zurück: Er muss neu geprüft werden.
  update public.weekly_staff_plans
     set status = 'draft', approved_by = null, approved_at = null
   where id = coalesce(new.plan_id, old.plan_id) and status = 'approved';
  return null;
end;
$$;
create trigger employee_shifts_after after insert or update or delete on public.employee_shifts
  for each row execute function public.bigi_shift_after();

-- -----------------------------------------------------------------------------
-- Hilfsfunktion für Einstellungen
-- -----------------------------------------------------------------------------
create or replace function public.bigi_setting_numeric(p_key text, p_default numeric)
returns numeric
language sql stable security definer
set search_path = public, pg_temp
as $$
  select coalesce((select (value #>> '{}')::numeric from public.company_settings where key = p_key), p_default);
$$;

-- -----------------------------------------------------------------------------
-- Deterministische Prüfung
-- severity: 'error' blockiert die Freigabe, 'warning' muss zur Kenntnis genommen werden, 'info'.
-- -----------------------------------------------------------------------------
create or replace function public.bigi_validate_staff_plan(p_plan_id uuid)
returns table (severity text, code text, employee_id uuid, work_date date, message text)
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_plan          public.weekly_staff_plans;
  v_week_end      date;
  v_min_rest      numeric := public.bigi_setting_numeric('staff.min_rest_hours', 11);
  v_max_daily     numeric := public.bigi_setting_numeric('staff.max_daily_hours', 10);
  v_break_after   numeric := public.bigi_setting_numeric('staff.break_after_hours', 6);
  v_rest_days     numeric := public.bigi_setting_numeric('staff.min_rest_days_per_week', 1);
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  select * into v_plan from public.weekly_staff_plans where id = p_plan_id;
  if v_plan.id is null then
    raise exception 'Plan nicht gefunden' using errcode = 'P0002';
  end if;
  v_week_end := v_plan.week_start + 6;

  -- Schichten außerhalb der Planwoche
  return query
  select 'error', 'outside_week', s.employee_id, s.work_date,
         format('Schicht am %s liegt außerhalb der Planwoche', to_char(s.work_date, 'DD.MM.'))
    from public.employee_shifts s
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     and s.work_date not between v_plan.week_start and v_week_end;

  -- Abweichender Standort
  return query
  select 'error', 'location_mismatch', s.employee_id, s.work_date,
         'Schicht an einem anderen Standort als dem des Plans'
    from public.employee_shifts s
   where s.plan_id = p_plan_id and v_plan.location_id is not null and s.location_id <> v_plan.location_id;

  -- Person ist dem Standort der Schicht nicht zugeordnet
  return query
  select 'error', 'location_not_assigned', s.employee_id, s.work_date,
         format('%s %s ist dem Standort der Schicht nicht zugeordnet', e.first_name, e.last_name)
    from public.employee_shifts s
    join public.employee_profiles e on e.id = s.employee_id
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     and not exists (select 1 from public.employee_locations el
                      where el.employee_id = s.employee_id and el.location_id = s.location_id and el.active);

  -- Inaktive Person
  return query
  select distinct 'error', 'inactive_employee', s.employee_id, null::date,
         format('%s %s ist nicht aktiv', e.first_name, e.last_name)
    from public.employee_shifts s
    join public.employee_profiles e on e.id = s.employee_id
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped') and not e.active;

  -- Überschneidung mit freigegebenen/veröffentlichten Plänen anderer Standorte (im selben Plan per Constraint)
  return query
  select 'error', 'cross_plan_overlap', a.employee_id, a.work_date,
         format('Überschneidung mit einer Schicht eines anderen Plans (%s–%s)',
                to_char(b.starts_at at time zone 'Europe/Rome', 'DD.MM. HH24:MI'),
                to_char(b.ends_at at time zone 'Europe/Rome', 'HH24:MI'))
    from public.employee_shifts a
    join public.employee_shifts b on b.employee_id = a.employee_id and b.plan_id <> a.plan_id
    join public.weekly_staff_plans pb on pb.id = b.plan_id and pb.status in ('approved', 'published')
   where a.plan_id = p_plan_id
     and a.status not in ('cancelled', 'swapped') and b.status not in ('cancelled', 'swapped')
     and tstzrange(a.starts_at, a.ends_at, '[)') && tstzrange(b.starts_at, b.ends_at, '[)');

  -- Abwesenheiten
  return query
  select 'error', 'absence', s.employee_id, s.work_date,
         format('Schicht während einer Abwesenheit (%s)', ab.kind)
    from public.employee_shifts s
    join public.employee_absences ab on ab.employee_id = s.employee_id and ab.status = 'approved'
     and tstzrange(ab.starts_at, ab.ends_at, '[)') && tstzrange(s.starts_at, s.ends_at, '[)')
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped');

  -- Gewünschte Ruhetage aus den Planvorgaben
  return query
  select 'error', 'rest_day', s.employee_id, s.work_date,
         format('Schicht an einem gewünschten Ruhetag (%s)', to_char(s.work_date, 'DD.MM.'))
    from public.employee_shifts s
    join public.weekly_staff_plan_targets t on t.plan_id = s.plan_id and t.employee_id = s.employee_id
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     and s.work_date = any (t.rest_dates);

  -- Nichtverfügbarkeit (wiederkehrender Wochentag oder bestimmtes Datum)
  return query
  select 'warning', 'unavailable', s.employee_id, s.work_date,
         coalesce('Nicht verfügbar: ' || av.note, 'Schicht in einem Zeitraum der Nichtverfügbarkeit')
    from public.employee_shifts s
    join public.employee_availability av on av.employee_id = s.employee_id and av.kind in ('unavailable', 'preferred_off')
   where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     and (av.on_date = s.work_date or av.weekday = extract(isodow from s.work_date))
     and (av.valid_from is null or s.work_date >= av.valid_from)
     and (av.valid_to is null or s.work_date <= av.valid_to)
     and (av.start_time is null or (
            (s.starts_at at time zone 'Europe/Rome')::time < av.end_time
        and (s.ends_at at time zone 'Europe/Rome')::time > av.start_time));

  -- Ruhezeit zwischen aufeinanderfolgenden Schichten (inkl. vorheriger freigegebener/veröffentlichter Pläne)
  return query
  with shifts as (
    select s.id, s.plan_id, s.employee_id, s.work_date, s.starts_at, s.ends_at
      from public.employee_shifts s
      join public.weekly_staff_plans p on p.id = s.plan_id
     where s.status not in ('cancelled', 'swapped')
       and (s.plan_id = p_plan_id or p.status in ('approved', 'published'))
       and s.employee_id in (select x.employee_id from public.employee_shifts x where x.plan_id = p_plan_id)
       and s.starts_at >= (v_plan.week_start - 2)::timestamp at time zone 'Europe/Rome'
       and s.starts_at <  (v_week_end + 2)::timestamp at time zone 'Europe/Rome'
  ), seq as (
    select sh.*, lag(sh.ends_at) over (partition by sh.employee_id order by sh.starts_at) as prev_end,
           lag(sh.work_date) over (partition by sh.employee_id order by sh.starts_at) as prev_date
      from shifts sh
  ), contract as (
    select distinct on (c.employee_id) c.employee_id, c.min_rest_hours
      from public.employee_contracts c
     where c.valid_from <= v_week_end and (c.valid_to is null or c.valid_to >= v_plan.week_start)
     order by c.employee_id, c.valid_from desc
  )
  select 'error', 'min_rest', q.employee_id, q.work_date,
         format('Ruhezeit von %s Stunden zwischen zwei Schichten (mindestens %s)',
                round(extract(epoch from q.starts_at - q.prev_end) / 3600, 1),
                coalesce(ct.min_rest_hours, v_min_rest))
    from seq q
    left join contract ct on ct.employee_id = q.employee_id
   where q.plan_id = p_plan_id and q.prev_end is not null
     and q.prev_date is distinct from q.work_date            -- geteilte Dienste am selben Tag sind erlaubt
     and q.starts_at - q.prev_end < make_interval(secs => coalesce(ct.min_rest_hours, v_min_rest) * 3600);

  -- Tagesstunden und Pausen
  return query
  with daily as (
    select s.employee_id, s.work_date, sum(s.net_minutes) as minutes,
           sum(extract(epoch from s.ends_at - s.starts_at) / 60) as gross_minutes,
           bool_or(exists (select 1 from public.employee_shift_breaks b where b.shift_id = s.id)) as has_break,
           max(extract(epoch from s.ends_at - s.starts_at) / 3600) as longest_shift_h
      from public.employee_shifts s
     where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     group by s.employee_id, s.work_date
  ), contract as (
    select distinct on (c.employee_id) c.employee_id, c.max_daily_hours
      from public.employee_contracts c
     where c.valid_from <= v_week_end and (c.valid_to is null or c.valid_to >= v_plan.week_start)
     order by c.employee_id, c.valid_from desc
  )
  select 'error', 'max_daily_hours', d.employee_id, d.work_date,
         format('%s Nettostunden am Tag (maximal %s)', round(d.minutes / 60.0, 2), coalesce(ct.max_daily_hours, v_max_daily))
    from daily d left join contract ct on ct.employee_id = d.employee_id
   where d.minutes / 60.0 > coalesce(ct.max_daily_hours, v_max_daily)
  union all
  select 'warning', 'break_required', d.employee_id, d.work_date,
         format('Schicht von %s Stunden ohne erfasste Pause', round(d.longest_shift_h, 1))
    from daily d
   where d.longest_shift_h > v_break_after and not d.has_break;

  -- Wochenstunden gegenüber Planvorgabe oder Vertrag
  return query
  with weekly as (
    select s.employee_id, sum(s.net_minutes) / 60.0 as hours, count(distinct s.work_date) as days
      from public.employee_shifts s
     where s.plan_id = p_plan_id and s.status not in ('cancelled', 'swapped')
     group by s.employee_id
  ), contract as (
    select distinct on (c.employee_id) c.employee_id, c.weekly_hours, c.rest_days_per_week
      from public.employee_contracts c
     where c.valid_from <= v_week_end and (c.valid_to is null or c.valid_to >= v_plan.week_start)
     order by c.employee_id, c.valid_from desc
  ), required as (
    select coalesce(w.employee_id, t.employee_id) as employee_id,
           coalesce(w.hours, 0) as hours, coalesce(w.days, 0) as days,
           coalesce(t.target_hours, ct.weekly_hours) as target,
           case when t.target_hours is not null then 'vorgegebenen' else 'vertraglichen' end as kind,
           coalesce(ct.rest_days_per_week, v_rest_days) as rest_days
      from weekly w
      full join (select * from public.weekly_staff_plan_targets where plan_id = p_plan_id) t on t.employee_id = w.employee_id
      left join contract ct on ct.employee_id = coalesce(w.employee_id, t.employee_id)
  )
  select 'warning', 'weekly_hours', r.employee_id, null::date,
         format('%s geplante Stunden bei %s %s (Differenz %s)', round(r.hours, 2), r.target, r.kind,
                to_char(round(r.hours - r.target, 2), 'SG990.00'))
    from required r
   where r.target is not null and abs(r.hours - r.target) >= 0.25
  union all
  select 'info', 'no_contract', r.employee_id, null::date, 'Kein gültiger Vertrag erfasst'
    from required r where r.target is null
  union all
  select 'error', 'rest_days', r.employee_id, null::date,
         format('%s Arbeitstage: mindestens %s Ruhetage erforderlich', r.days, r.rest_days)
    from required r where r.days > 7 - r.rest_days;
end;
$$;

-- -----------------------------------------------------------------------------
-- Lebenszyklus des Plans
-- -----------------------------------------------------------------------------
create or replace function public.bigi_set_staff_plan_status(p_plan_id uuid, p_status text)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_plan public.weekly_staff_plans;
  v_errors integer;
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  select * into v_plan from public.weekly_staff_plans where id = p_plan_id for update;
  if v_plan.id is null then
    raise exception 'Plan nicht gefunden' using errcode = 'P0002';
  end if;

  if p_status in ('approved', 'published') then
    select count(*) into v_errors from public.bigi_validate_staff_plan(p_plan_id) v where v.severity = 'error';
    if v_errors > 0 then
      raise exception 'Der Plan enthält % blockierende Fehler', v_errors using errcode = '23514';
    end if;
  end if;

  if not (
       (v_plan.status = 'draft'     and p_status in ('proposed', 'approved', 'archived'))
    or (v_plan.status = 'proposed'  and p_status in ('draft', 'approved', 'archived'))
    or (v_plan.status = 'approved'  and p_status in ('draft', 'published', 'archived'))
    or (v_plan.status = 'published' and p_status = 'archived')) then
    raise exception 'Statuswechsel nicht erlaubt: % → %', v_plan.status, p_status using errcode = '23514';
  end if;

  if p_status = 'published' then
    -- die zuvor veröffentlichte Version derselben Woche wird archiviert
    update public.weekly_staff_plans
       set status = 'archived'
     where status = 'published' and week_start = v_plan.week_start and id <> v_plan.id
       and location_id is not distinct from v_plan.location_id;
  end if;

  update public.weekly_staff_plans
     set status = p_status,
         approved_by  = case when p_status = 'approved' then auth.uid() else approved_by end,
         approved_at  = case when p_status = 'approved' then now() else approved_at end,
         published_at = case when p_status = 'published' then now() else published_at end
   where id = p_plan_id;
end;
$$;

-- Neue bearbeitbare Version eines Plans (veröffentlichte Pläne werden nie direkt geändert).
create or replace function public.bigi_clone_staff_plan(p_plan_id uuid)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_src public.weekly_staff_plans;
  v_new uuid;
  v_map record;
  v_new_shift uuid;
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  select * into v_src from public.weekly_staff_plans where id = p_plan_id;
  if v_src.id is null then
    raise exception 'Plan nicht gefunden' using errcode = 'P0002';
  end if;

  insert into public.weekly_staff_plans (location_id, week_start, version, status, source, based_on, notes)
  values (v_src.location_id, v_src.week_start,
          (select max(version) + 1 from public.weekly_staff_plans
            where week_start = v_src.week_start and location_id is not distinct from v_src.location_id),
          'draft', 'copy', v_src.id, v_src.notes)
  returning id into v_new;

  insert into public.weekly_staff_plan_targets (plan_id, employee_id, target_hours, daily_hours, rest_dates, note)
  select v_new, employee_id, target_hours, daily_hours, rest_dates, note
    from public.weekly_staff_plan_targets where plan_id = v_src.id;

  for v_map in select * from public.employee_shifts where plan_id = v_src.id and status not in ('cancelled', 'swapped') loop
    insert into public.employee_shifts (plan_id, employee_id, location_id, work_date, starts_at, ends_at, role, status, is_overtime, notes)
    values (v_new, v_map.employee_id, v_map.location_id, v_map.work_date, v_map.starts_at, v_map.ends_at,
            v_map.role, 'planned', v_map.is_overtime, v_map.notes)
    returning id into v_new_shift;
    insert into public.employee_shift_breaks (shift_id, starts_at, ends_at, paid)
    select v_new_shift, starts_at, ends_at, paid from public.employee_shift_breaks where shift_id = v_map.id;
  end loop;

  return v_new;
end;
$$;

-- Selbstauskunft für Mitarbeitende: nur eigene Schichten veröffentlichter Pläne.
create or replace function public.bigi_my_shifts(p_from date, p_to date)
returns table (shift_id uuid, location_id uuid, work_date date, starts_at timestamptz, ends_at timestamptz,
               role text, net_minutes integer, breaks jsonb)
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_employee uuid := public.bigi_current_employee_id();
begin
  if v_employee is null or not public.bigi_has_permission('shifts.view_own') then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  if p_to < p_from or p_to - p_from > 62 then
    raise exception 'Ungültiger Zeitraum' using errcode = '22023';
  end if;
  return query
    select s.id, s.location_id, s.work_date, s.starts_at, s.ends_at, s.role, s.net_minutes,
           coalesce((select jsonb_agg(jsonb_build_object('starts_at', b.starts_at, 'ends_at', b.ends_at) order by b.starts_at)
                       from public.employee_shift_breaks b where b.shift_id = s.id), '[]'::jsonb)
      from public.employee_shifts s
      join public.weekly_staff_plans p on p.id = s.plan_id and p.status = 'published'
     where s.employee_id = v_employee and s.status not in ('cancelled', 'swapped')
       and s.work_date between p_from and p_to
     order by s.starts_at;
end;
$$;

-- -----------------------------------------------------------------------------
-- Trigger, RLS (nur Admin; Mitarbeitende nutzen bigi_my_shifts)
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['employee_contracts', 'employee_availability', 'employee_absences',
                           'weekly_staff_plans', 'weekly_staff_plan_targets', 'employee_shifts'] loop
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.bigi_touch()', t || '_touch', t);
  end loop;
  foreach t in array array['employee_contracts', 'employee_absences', 'weekly_staff_plans', 'employee_shifts'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.bigi_audit_trigger()', t || '_audit', t);
  end loop;
  foreach t in array array['employee_contracts', 'employee_availability', 'employee_absences', 'weekly_staff_plans',
                           'weekly_staff_plan_targets', 'employee_shifts', 'employee_shift_breaks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin())', t || '_admin', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end;
$$;

-- Statuswechsel laufen über bigi_set_staff_plan_status (Prüfungsschranke).
create or replace function public.bigi_guard_plan_status()
returns trigger
language plpgsql
as $$
begin
  if new.status is distinct from old.status
     and new.status in ('approved', 'published')
     and current_setting('bigi.plan_status_rpc', true) is distinct from 'on'
     and pg_trigger_depth() = 1
     and auth.uid() is not null then
    raise exception 'Zum Freigeben oder Veröffentlichen bigi_set_staff_plan_status verwenden' using errcode = '42501';
  end if;
  return new;
end;
$$;
create trigger weekly_staff_plans_guard_status before update on public.weekly_staff_plans
  for each row execute function public.bigi_guard_plan_status();

-- Die RPC markiert ihre eigene Transaktion, damit die Schranke sie durchlässt
create or replace function public.bigi_set_staff_plan_status_rpc(p_plan_id uuid, p_status text)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  perform set_config('bigi.plan_status_rpc', 'on', true);
  perform public.bigi_set_staff_plan_status(p_plan_id, p_status);
  perform set_config('bigi.plan_status_rpc', 'off', true);
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'public.bigi_validate_staff_plan(uuid)',
    'public.bigi_set_staff_plan_status_rpc(uuid, text)',
    'public.bigi_clone_staff_plan(uuid)',
    'public.bigi_my_shifts(date, date)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  -- interne Einstiegspunkte
  revoke all on function public.bigi_set_staff_plan_status(uuid, text) from public, anon, authenticated;
  revoke all on function public.bigi_recompute_shift_minutes(uuid) from public, anon, authenticated;
end;
$$;
