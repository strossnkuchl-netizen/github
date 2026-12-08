-- =============================================================================
-- BIGI — Migration 02: Tischpläne, Gästegedächtnis (CRM), intelligente Reservierungen
--
-- Aufbau:
--   * restaurant_tables  = dauerhafte Identität eines Tisches (wird nie physisch gelöscht).
--   * floor_plan_versions + floor_plan_elements = Anordnungen (saisonal, wiederherstellbar).
--   * reservation_tables enthält einen tstzrange mit EXCLUDE-Constraint: Zwei aktive
--     Reservierungen können denselben Tisch nie zu überlappenden Zeiten belegen,
--     auch nicht bei gleichzeitigen Schreibzugriffen.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Tischplan
-- -----------------------------------------------------------------------------
create table public.restaurant_areas (
  id           uuid primary key default gen_random_uuid(),
  location_id  uuid not null references public.locations (id) on delete restrict,
  name         text not null check (length(trim(name)) between 1 and 60),
  kind         text not null check (kind in ('indoor', 'outdoor')),
  sort_order   integer not null default 0,
  active       boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid,
  unique (location_id, name)
);

create table public.restaurant_tables (
  id              uuid primary key default gen_random_uuid(),
  location_id     uuid not null references public.locations (id) on delete restrict,
  area_id         uuid not null references public.restaurant_areas (id) on delete restrict,
  code            text not null check (length(trim(code)) between 1 and 30),   -- z. B. I1, E1, S7, Garten 4
  display_number  text,                                                       -- die Nummer auf dem Tisch
  label           text,
  shape           text not null default 'square'
                    check (shape in ('square', 'rectangle', 'round', 'oval', 'high', 'long')),
  seats           integer not null default 4 check (seats between 1 and 40),
  min_seats       integer not null default 1 check (min_seats >= 1),
  combinable      boolean not null default true,
  status          text not null default 'available' check (status in ('available', 'unavailable')),
  active          boolean not null default true,
  archived_at     timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  created_by      uuid,
  updated_by      uuid,
  check (min_seats <= seats)
);
create unique index restaurant_tables_code_uq on public.restaurant_tables (location_id, lower(code)) where active;
create index restaurant_tables_area_idx on public.restaurant_tables (area_id);

create table public.floor_plan_versions (
  id           uuid primary key default gen_random_uuid(),
  location_id  uuid not null references public.locations (id) on delete restrict,
  name         text not null,
  season       text check (season in ('all', 'summer', 'winter', 'event')),
  is_active    boolean not null default false,
  canvas_width  integer not null default 1000 check (canvas_width between 200 and 10000),
  canvas_height integer not null default 700  check (canvas_height between 200 and 10000),
  notes        text,
  based_on     uuid references public.floor_plan_versions (id) on delete set null,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid
);
create unique index floor_plan_versions_one_active on public.floor_plan_versions (location_id) where is_active;

create table public.floor_plan_elements (
  id            uuid primary key default gen_random_uuid(),
  version_id    uuid not null references public.floor_plan_versions (id) on delete cascade,
  element_type  text not null check (element_type in ('table', 'counter', 'entrance', 'wall', 'passage', 'label', 'area')),
  table_id      uuid references public.restaurant_tables (id) on delete restrict,
  area_id       uuid references public.restaurant_areas (id) on delete set null,
  label         text,
  x             numeric(8,2) not null default 0,
  y             numeric(8,2) not null default 0,
  width         numeric(8,2) not null default 60 check (width > 0),
  height        numeric(8,2) not null default 60 check (height > 0),
  rotation      numeric(6,2) not null default 0 check (rotation > -360 and rotation < 360),
  z_index       integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid,
  check ((element_type = 'table') = (table_id is not null))
);
create unique index floor_plan_elements_table_uq on public.floor_plan_elements (version_id, table_id) where table_id is not null;

-- -----------------------------------------------------------------------------
-- Gästegedächtnis
-- -----------------------------------------------------------------------------
create table public.customers (
  id                     uuid primary key default gen_random_uuid(),
  first_name             text not null check (length(trim(first_name)) between 1 and 80),
  last_name              text check (last_name is null or length(trim(last_name)) <= 80),
  phone                  text,
  email                  text,
  preferred_location_id  uuid references public.locations (id) on delete set null,
  operational_notes      text,
  occasions              jsonb not null default '[]'::jsonb,  -- nur wenn freiwillig mitgeteilt
  privacy_basis          text check (privacy_basis in ('consent', 'contract', 'legitimate_interest')),
  consent_at             timestamptz,
  retention_until        date,
  anonymized_at          timestamptz,
  active                 boolean not null default true,
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  created_by             uuid,
  updated_by             uuid
);
create index customers_name_idx on public.customers (lower(last_name), lower(first_name));

create table public.customer_preferences (
  id            uuid primary key default gen_random_uuid(),
  customer_id   uuid not null references public.customers (id) on delete cascade,
  location_id   uuid references public.locations (id) on delete cascade,
  category      text not null check (category in ('area', 'dish', 'drink', 'seating', 'service', 'dietary', 'other')),
  value         text not null check (length(trim(value)) between 1 and 300),
  condition     text,
  -- explicit = vom Gast mitgeteilt; observed = vom Personal beobachtete Gewohnheit; ai_suggestion = abgeleitet, unbestätigt
  source        text not null check (source in ('explicit', 'observed', 'ai_suggestion')),
  confirmed_at  timestamptz,
  confirmed_by  uuid,
  active        boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid
);
create index customer_preferences_customer_idx on public.customer_preferences (customer_id) where active;

create table public.customer_table_preferences (
  id            uuid primary key default gen_random_uuid(),
  customer_id   uuid not null references public.customers (id) on delete cascade,
  table_id      uuid not null references public.restaurant_tables (id) on delete restrict,
  condition     text not null default 'any' check (condition in ('any', 'rain', 'sun', 'summer', 'winter', 'evening', 'lunch')),
  rank          smallint not null default 1 check (rank between 1 and 10),
  source        text not null check (source in ('explicit', 'observed', 'ai_suggestion')),
  confirmed_at  timestamptz,
  confirmed_by  uuid,
  active        boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid
);
create unique index customer_table_preferences_uq
  on public.customer_table_preferences (customer_id, table_id, condition) where active;

create table public.customer_vip_status (
  id           uuid primary key default gen_random_uuid(),
  customer_id  uuid not null references public.customers (id) on delete cascade,
  level        text not null check (level in ('standard', 'silver', 'gold', 'platinum')),
  source       text not null default 'manual' check (source in ('manual', 'ai_suggestion')),
  reason       text,
  valid_from   timestamptz not null default now(),
  valid_to     timestamptz,
  approved_by  uuid,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid
);
create unique index customer_vip_status_current_uq on public.customer_vip_status (customer_id)
  where valid_to is null and source = 'manual';

create table public.customer_visits (
  id              uuid primary key default gen_random_uuid(),
  customer_id     uuid not null references public.customers (id) on delete cascade,
  location_id     uuid not null references public.locations (id) on delete restrict,
  reservation_id  uuid,
  visited_at      timestamptz not null,
  covers          integer check (covers between 1 and 200),
  table_codes     text[],
  notes           text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  created_by      uuid,
  updated_by      uuid
);
create index customer_visits_customer_idx on public.customer_visits (customer_id, visited_at desc);
-- Der Umsatzverlauf wird hier bewusst NICHT gespeichert: Er ist Finanzdatum und
-- wird nur für die Geschäftsleitung aus Verkaufs-/Kassendaten abgeleitet.

-- -----------------------------------------------------------------------------
-- Reservierungen
-- -----------------------------------------------------------------------------
create table public.reservations (
  id                uuid primary key default gen_random_uuid(),
  location_id       uuid not null references public.locations (id) on delete restrict,
  customer_id       uuid references public.customers (id) on delete set null,
  guest_name        text not null check (length(trim(guest_name)) between 1 and 120),
  guest_phone       text,
  party_size        integer not null check (party_size between 1 and 200),
  starts_at         timestamptz not null,
  ends_at           timestamptz not null,
  status            text not null default 'confirmed'
                      check (status in ('requested', 'confirmed', 'seated', 'completed', 'cancelled', 'no_show')),
  area_preference   text check (area_preference in ('indoor', 'outdoor', 'any')),
  special_requests  text,
  notes             text,
  source            text not null default 'manual' check (source in ('manual', 'voice', 'ai', 'phone', 'walk_in', 'online')),
  idempotency_key   text unique,
  cancelled_at      timestamptz,
  cancel_reason     text,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  created_by        uuid,
  updated_by        uuid,
  check (ends_at > starts_at),
  check (ends_at - starts_at <= interval '12 hours')
);
create index reservations_location_time_idx on public.reservations (location_id, starts_at);
create index reservations_customer_idx on public.reservations (customer_id);

alter table public.customer_visits
  add constraint customer_visits_reservation_fk foreign key (reservation_id)
  references public.reservations (id) on delete set null;

create table public.reservation_tables (
  reservation_id  uuid not null references public.reservations (id) on delete cascade,
  table_id        uuid not null references public.restaurant_tables (id) on delete restrict,
  location_id     uuid not null references public.locations (id) on delete restrict,
  period          tstzrange not null,
  active          boolean not null default true,
  primary key (reservation_id, table_id),
  constraint reservation_tables_no_overlap
    exclude using gist (table_id with =, period with &&) where (active)
);
create index reservation_tables_table_period_idx on public.reservation_tables using gist (table_id, period);

create table public.reservation_events (
  id              uuid primary key default gen_random_uuid(),
  reservation_id  uuid not null references public.reservations (id) on delete cascade,
  event_type      text not null,
  payload         jsonb,
  actor_id        uuid default auth.uid(),
  origin          text not null default public.bigi_current_origin(),
  occurred_at     timestamptz not null default now()
);
create index reservation_events_reservation_idx on public.reservation_events (reservation_id, occurred_at);

-- Reservierungsstatus → ob die Tische belegt bleiben.
create or replace function public.bigi_reservation_holds_tables(p_status text)
returns boolean language sql immutable as $$
  select p_status in ('requested', 'confirmed', 'seated');
$$;

-- reservation_tables: Zeitraum/aktiv/Standort aus der Reservierung übernehmen und
-- prüfen, dass der Tisch zum selben Standort gehört und nutzbar ist.
create or replace function public.bigi_reservation_tables_fill()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  r public.reservations;
  t public.restaurant_tables;
begin
  select * into r from public.reservations where id = new.reservation_id;
  select * into t from public.restaurant_tables where id = new.table_id;
  if t.id is null or t.location_id <> r.location_id then
    raise exception 'Der Tisch gehört nicht zum Standort der Reservierung' using errcode = '23514';
  end if;
  if tg_op = 'INSERT' and (not t.active or t.status <> 'available') then
    raise exception 'Tisch % ist nicht verfügbar', t.code using errcode = '23514';
  end if;
  new.location_id := r.location_id;
  new.period := tstzrange(r.starts_at, r.ends_at, '[)');
  new.active := public.bigi_reservation_holds_tables(r.status);
  return new;
end;
$$;
create trigger reservation_tables_fill before insert or update on public.reservation_tables
  for each row execute function public.bigi_reservation_tables_fill();

-- reservation_tables synchron halten, wenn sich Zeit oder Status ändern.
create or replace function public.bigi_reservations_sync_tables()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if new.starts_at is distinct from old.starts_at
     or new.ends_at is distinct from old.ends_at
     or new.status is distinct from old.status then
    update public.reservation_tables
       set period = tstzrange(new.starts_at, new.ends_at, '[)'),
           active = public.bigi_reservation_holds_tables(new.status)
     where reservation_id = new.id;
    insert into public.reservation_events (reservation_id, event_type, payload)
    values (new.id, 'updated', jsonb_build_object(
      'status', jsonb_build_array(old.status, new.status),
      'starts_at', jsonb_build_array(old.starts_at, new.starts_at),
      'ends_at', jsonb_build_array(old.ends_at, new.ends_at)));
  end if;
  return null;
end;
$$;
create trigger reservations_sync_tables after update on public.reservations
  for each row execute function public.bigi_reservations_sync_tables();

-- Ein Tisch mit künftigen Reservierungen kann nicht deaktiviert werden.
create or replace function public.bigi_guard_table_deactivation()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_count integer;
begin
  if (old.active and not new.active) or (old.status = 'available' and new.status = 'unavailable') then
    select count(*) into v_count
      from public.reservation_tables rt
     where rt.table_id = old.id and rt.active and upper(rt.period) > now();
    if v_count > 0 then
      raise exception 'Tisch % hat % künftige Reservierungen: diese vor dem Deaktivieren umbuchen', old.code, v_count
        using errcode = '23514';
    end if;
  end if;
  if not new.active and new.archived_at is null then
    new.archived_at := now();
  end if;
  return new;
end;
$$;
create trigger restaurant_tables_guard before update on public.restaurant_tables
  for each row execute function public.bigi_guard_table_deactivation();

-- -----------------------------------------------------------------------------
-- RPC: Verfügbarkeit, Anlegen, Stornieren
-- -----------------------------------------------------------------------------
create or replace function public.bigi_find_available_tables(
  p_location uuid, p_starts_at timestamptz, p_ends_at timestamptz, p_party_size integer default null)
returns table (table_id uuid, code text, area_name text, area_kind text, seats integer, shape text)
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.bigi_has_permission('reservations.manage', p_location) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  if p_ends_at <= p_starts_at then
    raise exception 'Ungültiger Zeitraum' using errcode = '22023';
  end if;
  return query
    select t.id, t.code, a.name, a.kind, t.seats, t.shape
      from public.restaurant_tables t
      join public.restaurant_areas a on a.id = t.area_id
      -- nur Tische, die in der aktiven Anordnung platziert sind
      join public.floor_plan_versions v on v.location_id = t.location_id and v.is_active
      join public.floor_plan_elements e on e.version_id = v.id and e.table_id = t.id
     where t.location_id = p_location and t.active and t.status = 'available' and a.active
       and (p_party_size is null or t.seats >= p_party_size or t.combinable)
       and not exists (
         select 1 from public.reservation_tables rt
          where rt.table_id = t.id and rt.active
            and rt.period && tstzrange(p_starts_at, p_ends_at, '[)'))
     order by a.sort_order, t.seats, t.code;
end;
$$;

create or replace function public.bigi_create_reservation(
  p_location         uuid,
  p_starts_at        timestamptz,
  p_party_size       integer,
  p_table_ids        uuid[],
  p_guest_name       text,
  p_customer_id      uuid default null,
  p_duration_minutes integer default null,
  p_guest_phone      text default null,
  p_special_requests text default null,
  p_notes            text default null,
  p_source           text default 'manual',
  p_idempotency_key  text default null)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_id       uuid;
  v_minutes  integer;
  v_seats    integer;
  v_count    integer;
begin
  if not public.bigi_has_permission('reservations.manage', p_location) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;

  if p_idempotency_key is not null then
    select id into v_id from public.reservations where idempotency_key = p_idempotency_key;
    if v_id is not null then
      return v_id;
    end if;
  end if;

  v_minutes := coalesce(p_duration_minutes,
                        (select (value #>> '{}')::int from public.company_settings where key = 'reservations.default_minutes'),
                        120);
  if v_minutes not between 15 and 720 then
    raise exception 'Ungültige Dauer' using errcode = '22023';
  end if;

  if p_table_ids is not null and cardinality(p_table_ids) > 0 then
    select count(*), coalesce(sum(seats), 0) into v_count, v_seats
      from public.restaurant_tables
     where id = any (p_table_ids) and location_id = p_location and active;
    if v_count <> cardinality(array(select distinct unnest(p_table_ids))) then
      raise exception 'Ungültige Tische für diesen Standort' using errcode = '22023';
    end if;
    if v_seats < p_party_size then
      raise exception 'Zu wenig Plätze: % Plätze für % Personen', v_seats, p_party_size using errcode = '23514';
    end if;
  end if;

  insert into public.reservations (location_id, customer_id, guest_name, guest_phone, party_size,
                                   starts_at, ends_at, special_requests, notes, source, idempotency_key)
  values (p_location, p_customer_id, trim(p_guest_name), p_guest_phone, p_party_size,
          p_starts_at, p_starts_at + make_interval(mins => v_minutes),
          p_special_requests, p_notes, p_source, p_idempotency_key)
  returning id into v_id;

  begin
    insert into public.reservation_tables (reservation_id, table_id, location_id, period)
    select v_id, tid, p_location, tstzrange(p_starts_at, p_starts_at + make_interval(mins => v_minutes), '[)')
      from (select distinct unnest(p_table_ids) as tid) s;
  exception when exclusion_violation then
    raise exception 'Tisch in diesem Zeitraum bereits belegt' using errcode = '23P01';
  end;

  insert into public.reservation_events (reservation_id, event_type, payload)
  values (v_id, 'created', jsonb_build_object('tables', p_table_ids, 'party_size', p_party_size));

  return v_id;
end;
$$;

create or replace function public.bigi_cancel_reservation(p_reservation_id uuid, p_reason text default null)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_location uuid;
begin
  select location_id into v_location from public.reservations where id = p_reservation_id for update;
  if v_location is null then
    raise exception 'Reservierung nicht gefunden' using errcode = 'P0002';
  end if;
  if not public.bigi_has_permission('reservations.manage', v_location) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  update public.reservations
     set status = 'cancelled', cancelled_at = now(), cancel_reason = p_reason
   where id = p_reservation_id and status in ('requested', 'confirmed');
  if not found then
    raise exception 'Die Reservierung kann in ihrem aktuellen Status nicht storniert werden' using errcode = '23514';
  end if;
end;
$$;

-- Live-Status pro Tisch für die Tischplan-Ansicht.
create or replace function public.bigi_floor_status(p_location uuid, p_at timestamptz default now())
returns table (table_id uuid, code text, state text, reservation_id uuid, guest_name text,
               party_size integer, starts_at timestamptz, vip_level text)
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not (public.bigi_has_permission('reservations.manage', p_location)
          or public.bigi_has_permission('floor_plan.edit', p_location)) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  return query
    select t.id, t.code,
           case
             when not t.active or t.status = 'unavailable' then 'unavailable'
             when r.status = 'seated' then 'occupied'
             when r.id is not null and vip.level in ('gold', 'platinum') then 'vip'
             when r.id is not null then 'reserved'
             else 'free'
           end,
           r.id, r.guest_name, r.party_size, r.starts_at, vip.level
      from public.restaurant_tables t
      left join lateral (
        select res.* from public.reservation_tables rt
          join public.reservations res on res.id = rt.reservation_id
         where rt.table_id = t.id and rt.active
           and rt.period && tstzrange(p_at - interval '30 minutes', p_at + interval '3 hours', '[)')
         order by abs(extract(epoch from res.starts_at - p_at)) limit 1) r on true
      left join lateral (
        select v.level from public.customer_vip_status v
         where v.customer_id = r.customer_id and v.source = 'manual'
           and v.valid_from <= p_at and (v.valid_to is null or v.valid_to > p_at)
         order by v.valid_from desc limit 1) vip on true
     where t.location_id = p_location;
end;
$$;

-- Eine Anordnung aktivieren (atomar: genau eine aktive pro Standort).
create or replace function public.bigi_activate_floor_plan(p_version_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_location uuid;
begin
  select location_id into v_location from public.floor_plan_versions where id = p_version_id for update;
  if v_location is null then
    raise exception 'Version nicht gefunden' using errcode = 'P0002';
  end if;
  if not public.bigi_has_permission('floor_plan.edit', v_location) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('bigi_floor:' || v_location::text, 0));
  update public.floor_plan_versions set is_active = false where location_id = v_location and is_active and id <> p_version_id;
  update public.floor_plan_versions set is_active = true where id = p_version_id;
end;
$$;

-- Eine Anordnung in eine neue (inaktive) Version kopieren: Saisonkonfigurationen und Wiederherstellungspunkte.
create or replace function public.bigi_clone_floor_plan(p_version_id uuid, p_name text, p_season text default null)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_src public.floor_plan_versions;
  v_new uuid;
begin
  select * into v_src from public.floor_plan_versions where id = p_version_id;
  if v_src.id is null then
    raise exception 'Version nicht gefunden' using errcode = 'P0002';
  end if;
  if not public.bigi_has_permission('floor_plan.edit', v_src.location_id) then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  insert into public.floor_plan_versions (location_id, name, season, canvas_width, canvas_height, based_on)
  values (v_src.location_id, p_name, coalesce(p_season, v_src.season), v_src.canvas_width, v_src.canvas_height, v_src.id)
  returning id into v_new;
  insert into public.floor_plan_elements (version_id, element_type, table_id, area_id, label, x, y, width, height, rotation, z_index)
  select v_new, element_type, table_id, area_id, label, x, y, width, height, rotation, z_index
    from public.floor_plan_elements where version_id = v_src.id;
  return v_new;
end;
$$;

-- DSGVO: Gast anonymisieren, aggregierte Historie bleibt erhalten.
create or replace function public.bigi_anonymize_customer(p_customer_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  update public.customers
     set first_name = 'Anonym', last_name = null, phone = null, email = null,
         operational_notes = null, occasions = '[]'::jsonb, anonymized_at = now(), active = false
   where id = p_customer_id;
  update public.customer_preferences set active = false where customer_id = p_customer_id;
  update public.customer_table_preferences set active = false where customer_id = p_customer_id;
  update public.reservations set guest_name = 'Anonym', guest_phone = null, notes = null, special_requests = null
   where customer_id = p_customer_id;
  update public.customer_visits set notes = null where customer_id = p_customer_id;
end;
$$;

-- -----------------------------------------------------------------------------
-- Trigger: Zeitstempel + Audit
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['restaurant_areas', 'restaurant_tables', 'floor_plan_versions', 'floor_plan_elements',
                           'customers', 'customer_preferences', 'customer_table_preferences',
                           'customer_vip_status', 'customer_visits', 'reservations'] loop
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.bigi_touch()', t || '_touch', t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.bigi_audit_trigger()', t || '_audit', t);
  end loop;
end;
$$;

-- -----------------------------------------------------------------------------
-- RLS
-- -----------------------------------------------------------------------------
alter table public.restaurant_areas            enable row level security;
alter table public.restaurant_tables           enable row level security;
alter table public.floor_plan_versions         enable row level security;
alter table public.floor_plan_elements         enable row level security;
alter table public.customers                   enable row level security;
alter table public.customer_preferences        enable row level security;
alter table public.customer_table_preferences  enable row level security;
alter table public.customer_vip_status         enable row level security;
alter table public.customer_visits             enable row level security;
alter table public.reservations                enable row level security;
alter table public.reservation_tables          enable row level security;
alter table public.reservation_events          enable row level security;

-- Admin
do $$
declare
  t text;
begin
  foreach t in array array['restaurant_areas', 'restaurant_tables', 'floor_plan_versions', 'floor_plan_elements',
                           'customers', 'customer_preferences', 'customer_table_preferences',
                           'customer_vip_status', 'customer_visits', 'reservations', 'reservation_tables',
                           'reservation_events'] loop
    execute format('create policy %I on public.%I for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin())', t || '_admin', t);
  end loop;
end;
$$;

-- Tischplan: lesen mit Reservierungs- oder Tischplan-Recht, schreiben mit floor_plan.edit.
create policy restaurant_areas_read on public.restaurant_areas for select to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id) or public.bigi_has_permission('floor_plan.edit', location_id));
create policy restaurant_areas_edit on public.restaurant_areas for all to authenticated
  using (public.bigi_has_permission('floor_plan.edit', location_id)) with check (public.bigi_has_permission('floor_plan.edit', location_id));

create policy restaurant_tables_read on public.restaurant_tables for select to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id) or public.bigi_has_permission('floor_plan.edit', location_id));
create policy restaurant_tables_edit on public.restaurant_tables for all to authenticated
  using (public.bigi_has_permission('floor_plan.edit', location_id)) with check (public.bigi_has_permission('floor_plan.edit', location_id));

create policy floor_plan_versions_read on public.floor_plan_versions for select to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id) or public.bigi_has_permission('floor_plan.edit', location_id));
create policy floor_plan_versions_edit on public.floor_plan_versions for insert to authenticated
  with check (public.bigi_has_permission('floor_plan.edit', location_id) and not is_active);
create policy floor_plan_versions_update on public.floor_plan_versions for update to authenticated
  using (public.bigi_has_permission('floor_plan.edit', location_id)) with check (public.bigi_has_permission('floor_plan.edit', location_id));

create policy floor_plan_elements_read on public.floor_plan_elements for select to authenticated
  using (exists (select 1 from public.floor_plan_versions v where v.id = version_id
                  and (public.bigi_has_permission('reservations.manage', v.location_id)
                       or public.bigi_has_permission('floor_plan.edit', v.location_id))));
create policy floor_plan_elements_edit on public.floor_plan_elements for all to authenticated
  using (exists (select 1 from public.floor_plan_versions v where v.id = version_id and public.bigi_has_permission('floor_plan.edit', v.location_id)))
  with check (exists (select 1 from public.floor_plan_versions v where v.id = version_id and public.bigi_has_permission('floor_plan.edit', v.location_id)));

-- Gäste: standortübergreifende Datensätze, lesbar für Personal mit customers.read oder reservations.manage.
create policy customers_read on public.customers for select to authenticated
  using (anonymized_at is null and (public.bigi_has_permission('customers.read') or public.bigi_has_permission('reservations.manage')));
create policy customers_insert on public.customers for insert to authenticated
  with check (public.bigi_has_permission('reservations.manage'));

create policy customer_preferences_read on public.customer_preferences for select to authenticated
  using (active and (public.bigi_has_permission('customers.read') or public.bigi_has_permission('reservations.manage')));
-- Personal darf nur ausdrückliche/beobachtete Vorlieben erfassen; ai_suggestion-Zeilen kommen vom Backend.
create policy customer_preferences_insert on public.customer_preferences for insert to authenticated
  with check (public.bigi_has_permission('customers.preferences.write') and source in ('explicit', 'observed'));

create policy customer_table_preferences_read on public.customer_table_preferences for select to authenticated
  using (active and (public.bigi_has_permission('customers.read') or public.bigi_has_permission('reservations.manage')));
create policy customer_table_preferences_insert on public.customer_table_preferences for insert to authenticated
  with check (public.bigi_has_permission('customers.preferences.write') and source in ('explicit', 'observed'));

create policy customer_vip_status_read on public.customer_vip_status for select to authenticated
  using (public.bigi_has_permission('reservations.manage') or public.bigi_has_permission('customers.read'));

create policy customer_visits_read on public.customer_visits for select to authenticated
  using (public.bigi_has_permission('customers.read', location_id) or public.bigi_has_permission('reservations.manage', location_id));

-- Reservierungen: standortbezogen. Anlegen über bigi_create_reservation (Tische + Prüfungen).
create policy reservations_read on public.reservations for select to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id));
create policy reservations_update on public.reservations for update to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id))
  with check (public.bigi_has_permission('reservations.manage', location_id));
create policy reservation_tables_read on public.reservation_tables for select to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id));
create policy reservation_tables_write on public.reservation_tables for all to authenticated
  using (public.bigi_has_permission('reservations.manage', location_id))
  with check (public.bigi_has_permission('reservations.manage', location_id));
create policy reservation_events_read on public.reservation_events for select to authenticated
  using (exists (select 1 from public.reservations r where r.id = reservation_id
                  and public.bigi_has_permission('reservations.manage', r.location_id)));

revoke all on public.restaurant_areas, public.restaurant_tables, public.floor_plan_versions,
              public.floor_plan_elements, public.customers, public.customer_preferences,
              public.customer_table_preferences, public.customer_vip_status, public.customer_visits,
              public.reservations, public.reservation_tables, public.reservation_events
  from anon;
revoke delete on public.restaurant_tables, public.reservations, public.customers from authenticated;
revoke insert, update, delete on public.reservation_events from authenticated;

do $$
declare
  f text;
begin
  foreach f in array array[
    'public.bigi_find_available_tables(uuid, timestamptz, timestamptz, integer)',
    'public.bigi_create_reservation(uuid, timestamptz, integer, uuid[], text, uuid, integer, text, text, text, text, text)',
    'public.bigi_cancel_reservation(uuid, text)',
    'public.bigi_floor_status(uuid, timestamptz)',
    'public.bigi_activate_floor_plan(uuid)',
    'public.bigi_clone_floor_plan(uuid, text, text)',
    'public.bigi_anonymize_customer(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;
