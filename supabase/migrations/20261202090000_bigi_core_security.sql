-- =============================================================================
-- BIGI — Business Intelligence
-- Migration 01: Vorabprüfung, Kernsicherheit, Berechtigungen, Audit, KI-Infrastruktur
--
-- Diese Migration ist ADDITIV. Sie löscht oder erzeugt keine bestehenden
-- Objekte neu (profiles, locations, products, suppliers, inventory, ... bleiben
-- unberührt). Ein Vorabprüfungs-Block bricht die gesamte Migration ab, wenn das
-- Live-Schema nicht den untenstehenden Annahmen entspricht – so wird nichts
-- nur halb angewendet.
-- =============================================================================

create extension if not exists pgcrypto;
create extension if not exists btree_gist;

-- -----------------------------------------------------------------------------
-- Vorabprüfung
-- -----------------------------------------------------------------------------
do $$
declare
  v_missing  text[] := '{}';
  v_wrong    text[] := '{}';
  v_existing text[];
  v_table    text;
  v_type     text;
begin
  -- Bestehende Tabellen, auf denen dieses Modul aufbaut: id muss uuid sein.
  foreach v_table in array array['profiles', 'locations', 'products', 'suppliers'] loop
    select c.data_type into v_type
      from information_schema.columns c
     where c.table_schema = 'public' and c.table_name = v_table and c.column_name = 'id';
    if v_type is null then
      v_missing := v_missing || v_table;
    elsif v_type <> 'uuid' then
      v_wrong := v_wrong || (v_table || '.id ist ' || v_type);
    end if;
  end loop;

  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'profiles' and column_name = 'role') then
    v_missing := v_missing || 'profiles.role'::text;
  end if;

  if cardinality(v_missing) > 0 or cardinality(v_wrong) > 0 then
    raise exception 'BIGI-Vorabprüfung fehlgeschlagen. Fehlend: %. Falscher Typ: %. supabase/inventory/schema_inventory.sql ausführen und abgleichen.',
      v_missing, v_wrong;
  end if;

  -- Keine der durch die BIGI-Migrationen eingeführten Tabellen darf bereits existieren.
  select array_agg(t.table_name::text order by t.table_name) into v_existing
    from information_schema.tables t
   where t.table_schema = 'public'
     and t.table_name = any (array[
       -- 01 Kern
       'permission_catalog', 'user_permissions', 'employee_profiles', 'employee_locations',
       'company_settings', 'audit_logs', 'ai_conversations', 'ai_messages',
       'ai_action_proposals', 'ai_action_approvals', 'ai_usage_logs',
       -- 02 Gäste / Tischplan / Reservierungen
       'restaurant_areas', 'restaurant_tables', 'floor_plan_versions', 'floor_plan_elements',
       'customers', 'customer_preferences', 'customer_table_preferences', 'customer_vip_status',
       'customer_visits', 'reservations', 'reservation_tables', 'reservation_events',
       -- 03 Personal
       'employee_contracts', 'employee_availability', 'employee_absences', 'weekly_staff_plans',
       'weekly_staff_plan_targets', 'employee_shifts', 'employee_shift_breaks',
       -- 04 Küche / Einkauf
       'recipes', 'recipe_ingredients', 'recipe_images', 'menu_versions', 'menu_items',
       'menu_item_allergens', 'product_batches', 'purchase_orders', 'purchase_order_lines'
     ]);

  if v_existing is not null then
    raise exception 'BIGI-Vorabprüfung fehlgeschlagen: Diese Tabellen existieren bereits und müssen zuerst abgeglichen werden: %', v_existing;
  end if;
end;
$$;

-- -----------------------------------------------------------------------------
-- Allgemeine Hilfsfunktionen
-- -----------------------------------------------------------------------------

-- Setzt updated_at / updated_by bei jeder Änderung und created_by beim Einfügen.
create or replace function public.bigi_touch()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := coalesce(new.created_at, now());
    new.created_by := coalesce(new.created_by, auth.uid());
  end if;
  new.updated_at := now();
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  return new;
end;
$$;

-- -----------------------------------------------------------------------------
-- Mitarbeitende und Standortzuordnung (benötigt von den Zugriffs-Hilfsfunktionen)
-- -----------------------------------------------------------------------------
create table public.employee_profiles (
  id              uuid primary key default gen_random_uuid(),
  profile_id      uuid unique references public.profiles (id) on delete set null,
  first_name      text not null check (length(trim(first_name)) between 1 and 80),
  last_name       text not null check (length(trim(last_name)) between 1 and 80),
  role_title      text,
  skills          text[] not null default '{}',
  hired_on        date,
  notes           text,
  active          boolean not null default true,
  archived_at     timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  created_by      uuid,
  updated_by      uuid
);
comment on table public.employee_profiles is
  'Personalstamm. profile_id verknüpft mit einem App-Login (optional: nicht alle Mitarbeitenden nutzen die App).';

create table public.employee_locations (
  id           uuid primary key default gen_random_uuid(),
  employee_id  uuid not null references public.employee_profiles (id) on delete cascade,
  location_id  uuid not null references public.locations (id) on delete restrict,
  is_primary   boolean not null default false,
  active       boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid,
  unique (employee_id, location_id)
);
create unique index employee_locations_one_primary
  on public.employee_locations (employee_id) where is_primary and active;
create index employee_locations_location_idx on public.employee_locations (location_id);

-- -----------------------------------------------------------------------------
-- Berechtigungen: Katalog NICHT-finanzieller Fähigkeiten, die ADMIN vergeben kann.
-- Finanzdaten sind nie vergebbar: Sie sind der Rolle 'admin' vorbehalten.
-- -----------------------------------------------------------------------------
create table public.permission_catalog (
  code         text primary key check (code ~ '^[a-z_]+(\.[a-z_]+)+$'),
  label        text not null,
  description  text,
  default_for_employees boolean not null default false
);

insert into public.permission_catalog (code, label, description, default_for_employees) values
  ('warehouse.read',              'Bestände einsehen',          'Bestände der zugewiesenen Standorte, ohne Preise', true),
  ('warehouse.load',              'Wareneingang',               'Wareneingänge erfassen', true),
  ('warehouse.unload',            'Warenausgang',               'Warenausgänge erfassen', true),
  ('warehouse.transfer',          'Umbuchungen',                'Umbuchungen zwischen berechtigten Standorten', false),
  ('vision.use',                  'Fotoerkennung',              'Kamera für Produkte', true),
  ('staff_ai.use',                'Lager-KI',                   'KI-Assistent für das Lager', true),
  ('shifts.view_own',             'Eigene Schichten ansehen',   'Nur veröffentlichte Schichten der Person', false),
  ('reservations.manage',         'Reservierungen verwalten',   'Anlegen, Ändern und Stornieren', false),
  ('floor_plan.edit',             'Tischpläne bearbeiten',      'Tischplan-Editor der zugewiesenen Standorte', false),
  ('customers.read',              'Gäste einsehen',             'Gästekarten ohne Umsatzdaten', false),
  ('customers.preferences.write', 'Gästevorlieben',             'Ausdrückliche Vorlieben erfassen', false);

create table public.user_permissions (
  id           uuid primary key default gen_random_uuid(),
  profile_id   uuid not null references public.profiles (id) on delete cascade,
  permission   text not null references public.permission_catalog (code) on delete restrict,
  location_id  uuid references public.locations (id) on delete cascade,  -- null = alle zugewiesenen Standorte
  granted_by   uuid,
  granted_at   timestamptz not null default now(),
  expires_at   timestamptz,
  revoked_at   timestamptz,
  revoked_by   uuid,
  note         text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid
);
create unique index user_permissions_active_uq
  on public.user_permissions (profile_id, permission, coalesce(location_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where revoked_at is null;

-- -----------------------------------------------------------------------------
-- Zugriffs-Hilfsfunktionen (SECURITY DEFINER, fester search_path, nur lesend)
-- -----------------------------------------------------------------------------
create or replace function public.bigi_is_admin()
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles p
     where p.id = auth.uid() and p.role::text = 'admin'
  );
$$;

create or replace function public.bigi_current_employee_id()
returns uuid
language sql stable security definer
set search_path = public, pg_temp
as $$
  select e.id from public.employee_profiles e
   where e.profile_id = auth.uid() and e.active
   limit 1;
$$;

create or replace function public.bigi_has_location(p_location uuid)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select public.bigi_is_admin() or exists (
    select 1
      from public.employee_profiles e
      join public.employee_locations el on el.employee_id = e.id
     where e.profile_id = auth.uid() and e.active
       and el.active and el.location_id = p_location
  );
$$;

-- p_location null = „an mindestens einem meiner Standorte“ (für standortübergreifende Objekte).
create or replace function public.bigi_has_permission(p_permission text, p_location uuid default null)
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select public.bigi_is_admin() or (
    exists (
      select 1 from public.user_permissions up
       where up.profile_id = auth.uid()
         and up.permission = p_permission
         and up.revoked_at is null
         and (up.expires_at is null or up.expires_at > now())
         and (p_location is null or up.location_id is null or up.location_id = p_location)
    )
    and (p_location is null or public.bigi_has_location(p_location))
  );
$$;

create or replace function public.bigi_my_access()
returns jsonb
language sql stable security definer
set search_path = public, pg_temp
as $$
  select jsonb_build_object(
    'user_id', auth.uid(),
    'is_admin', public.bigi_is_admin(),
    'employee_id', public.bigi_current_employee_id(),
    'locations', coalesce((
      select jsonb_agg(distinct el.location_id)
        from public.employee_locations el
        join public.employee_profiles e on e.id = el.employee_id
       where e.profile_id = auth.uid() and e.active and el.active), '[]'::jsonb),
    'permissions', coalesce((
      select jsonb_agg(jsonb_build_object('permission', up.permission, 'location_id', up.location_id))
        from public.user_permissions up
       where up.profile_id = auth.uid() and up.revoked_at is null
         and (up.expires_at is null or up.expires_at > now())), '[]'::jsonb)
  );
$$;

-- -----------------------------------------------------------------------------
-- Schutz gegen Selbst-Hochstufung auf der BESTEHENDEN Tabelle profiles
-- (additiver Trigger). Nur ein Admin oder ein Backend-Kontext ohne Benutzer-JWT
-- (Service-Rolle, SQL-Editor, Migrationen) darf profiles.role ändern.
-- -----------------------------------------------------------------------------
create or replace function public.bigi_guard_profile_role()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if new.role is distinct from old.role
     and auth.uid() is not null
     and not public.bigi_is_admin() then
    raise exception 'Nur die Geschäftsleitung darf Rollen ändern' using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists bigi_guard_profile_role on public.profiles;
create trigger bigi_guard_profile_role
  before update on public.profiles
  for each row execute function public.bigi_guard_profile_role();

-- -----------------------------------------------------------------------------
-- Unternehmenseinstellungen (Schlüssel/Wert, nur Admin)
-- -----------------------------------------------------------------------------
create table public.company_settings (
  key          text primary key check (key ~ '^[a-z_]+(\.[a-z_]+)*$'),
  value        jsonb not null,
  description  text,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  created_by   uuid,
  updated_by   uuid
);

insert into public.company_settings (key, value, description) values
  ('company.name',                 '"BIGI SRL"',        'Firmenname'),
  ('company.timezone',             '"Europe/Rome"',     'Betriebliche Zeitzone'),
  ('ai.max_requests_per_minute',   '20',                'KI-Anfragelimit pro Person und Minute'),
  ('ai.max_requests_per_day',      '500',               'KI-Tageslimit pro Person'),
  ('reservations.default_minutes', '120',               'Standarddauer einer Reservierung (Minuten)'),
  ('staff.min_rest_hours',         '11',                'Mindestruhezeit zwischen zwei Schichten (Stunden)'),
  ('staff.max_daily_hours',        '10',                'Maximale Tagesarbeitszeit (Tarifvertrag prüfen)'),
  ('staff.break_after_hours',      '6',                 'Pause verpflichtend ab dieser Stundenzahl'),
  ('staff.min_rest_days_per_week', '1',                 'Mindestanzahl Ruhetage pro Woche'),
  ('products.cost_column',         '"purchase_price"',  'Spalte in products mit dem Einkaufspreis');

-- -----------------------------------------------------------------------------
-- Audit-Protokoll (nur anhängen)
-- -----------------------------------------------------------------------------
create table public.audit_logs (
  id              uuid primary key default gen_random_uuid(),
  occurred_at     timestamptz not null default now(),
  actor_id        uuid,
  actor_role      text,
  action          text not null,
  entity          text not null,
  entity_id       text,
  location_id     uuid,
  before_data     jsonb,
  after_data      jsonb,
  origin          text not null default 'manual' check (origin in ('manual', 'ai', 'system', 'import')),
  ai_proposal_id  uuid,
  outcome         text not null default 'success' check (outcome in ('success', 'failure', 'denied')),
  details         jsonb
);
create index audit_logs_occurred_idx on public.audit_logs (occurred_at desc);
create index audit_logs_entity_idx   on public.audit_logs (entity, entity_id);
create index audit_logs_actor_idx    on public.audit_logs (actor_id, occurred_at desc);

create or replace function public.bigi_audit_immutable()
returns trigger
language plpgsql
as $$
begin
  raise exception 'audit_logs ist unveränderlich (nur anhängen)' using errcode = '42501';
end;
$$;

create trigger audit_logs_no_update before update or delete on public.audit_logs
  for each statement execute function public.bigi_audit_immutable();

-- Herkunft der aktuellen Transaktion: wird von RPCs gesetzt, die KI-Vorschläge
-- ausführen, mit: perform set_config('bigi.origin', 'ai', true);
create or replace function public.bigi_current_origin()
returns text
language sql stable
as $$
  select coalesce(nullif(current_setting('bigi.origin', true), ''), 'manual');
$$;

create or replace function public.bigi_write_audit(
  p_action text, p_entity text, p_entity_id text, p_location uuid,
  p_before jsonb, p_after jsonb, p_outcome text default 'success', p_details jsonb default null)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.audit_logs (actor_id, actor_role, action, entity, entity_id, location_id,
                                 before_data, after_data, origin, ai_proposal_id, outcome, details)
  values (auth.uid(),
          case when auth.uid() is null then 'system'
               when public.bigi_is_admin() then 'admin' else 'employee' end,
          p_action, p_entity, p_entity_id, p_location, p_before, p_after,
          public.bigi_current_origin(),
          nullif(current_setting('bigi.ai_proposal_id', true), '')::uuid,
          p_outcome, p_details);
end;
$$;
revoke all on function public.bigi_write_audit(text, text, text, uuid, jsonb, jsonb, text, jsonb) from public, anon, authenticated;

-- Allgemeiner Audit-Trigger auf Zeilenebene.
create or replace function public.bigi_audit_trigger()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_old jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_new jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_row jsonb := coalesce(v_new, v_old);
begin
  if tg_op = 'UPDATE' and (v_old - 'updated_at' - 'updated_by') = (v_new - 'updated_at' - 'updated_by') then
    return null;
  end if;
  perform public.bigi_write_audit(
    lower(tg_op), tg_table_name, v_row ->> 'id',
    nullif(v_row ->> 'location_id', '')::uuid, v_old, v_new);
  return null;
end;
$$;

-- -----------------------------------------------------------------------------
-- KI-Infrastruktur
-- -----------------------------------------------------------------------------
create table public.ai_conversations (
  id          uuid primary key default gen_random_uuid(),
  profile_id  uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  assistant   text not null check (assistant in ('executive', 'staff', 'chef', 'vision')),
  channel     text not null default 'text' check (channel in ('text', 'voice', 'shortcut', 'camera')),
  title       text,
  archived_at timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  created_by  uuid,
  updated_by  uuid
);
create index ai_conversations_profile_idx on public.ai_conversations (profile_id, updated_at desc);

create table public.ai_messages (
  id              uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.ai_conversations (id) on delete cascade,
  role            text not null check (role in ('user', 'assistant', 'tool')),
  content         text not null,
  tool_name       text,
  metadata        jsonb,
  created_at      timestamptz not null default now()
);
create index ai_messages_conversation_idx on public.ai_messages (conversation_id, created_at);

create table public.ai_action_proposals (
  id               uuid primary key default gen_random_uuid(),
  profile_id       uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  conversation_id  uuid references public.ai_conversations (id) on delete set null,
  action_type      text not null check (action_type in (
                     'create_reservation', 'cancel_reservation', 'upsert_customer_table_preference',
                     'add_customer_preference', 'stock_movement', 'floor_plan_update',
                     'staff_plan', 'supplier_order', 'recipe')),
  location_id      uuid references public.locations (id) on delete set null,
  summary          text not null,
  payload          jsonb not null,
  status           text not null default 'pending'
                     check (status in ('pending', 'approved', 'rejected', 'executed', 'failed', 'expired')),
  idempotency_key  text unique,
  expires_at       timestamptz not null default now() + interval '30 minutes',
  executed_at      timestamptz,
  result           jsonb,
  error            text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  created_by       uuid,
  updated_by       uuid
);
create index ai_action_proposals_profile_idx on public.ai_action_proposals (profile_id, created_at desc);

create table public.ai_action_approvals (
  id           uuid primary key default gen_random_uuid(),
  proposal_id  uuid not null references public.ai_action_proposals (id) on delete cascade,
  decided_by   uuid not null,
  decision     text not null check (decision in ('approved', 'rejected')),
  note         text,
  decided_at   timestamptz not null default now()
);

create table public.ai_usage_logs (
  id             uuid primary key default gen_random_uuid(),
  profile_id     uuid not null references public.profiles (id) on delete cascade,
  function_name  text not null,
  model          text,
  status         text not null default 'started'
                   check (status in ('started', 'success', 'error', 'rejected', 'rate_limited')),
  input_tokens   integer,
  output_tokens  integer,
  total_tokens   integer,
  latency_ms     integer,
  details        jsonb,
  created_at     timestamptz not null default now(),
  finished_at    timestamptz
);
create index ai_usage_logs_rate_idx on public.ai_usage_logs (profile_id, created_at desc);

-- Anfragelimit + Nutzungserfassung; von Edge Functions mit dem JWT der PERSON aufgerufen.
create or replace function public.bigi_ai_begin_request(p_function text)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_uid uuid := auth.uid();
  v_per_minute int := coalesce((select (value #>> '{}')::int from public.company_settings where key = 'ai.max_requests_per_minute'), 20);
  v_per_day    int := coalesce((select (value #>> '{}')::int from public.company_settings where key = 'ai.max_requests_per_day'), 500);
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if p_function is null or p_function !~ '^[a-z0-9-]{3,64}$' then
    raise exception 'invalid_function' using errcode = '22023';
  end if;

  -- Gleichzeitige Anfragen derselben Person serialisieren.
  perform pg_advisory_xact_lock(hashtextextended('bigi_ai:' || v_uid::text, 0));

  if (select count(*) from public.ai_usage_logs
       where profile_id = v_uid and created_at > now() - interval '1 minute') >= v_per_minute
     or (select count(*) from public.ai_usage_logs
          where profile_id = v_uid and created_at > now() - interval '1 day') >= v_per_day then
    insert into public.ai_usage_logs (profile_id, function_name, status, finished_at)
    values (v_uid, p_function, 'rate_limited', now());
    return null;
  end if;

  insert into public.ai_usage_logs (profile_id, function_name)
  values (v_uid, p_function)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.bigi_ai_end_request(
  p_id uuid, p_status text, p_model text default null,
  p_input_tokens int default null, p_output_tokens int default null,
  p_latency_ms int default null, p_details jsonb default null)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if p_status not in ('success', 'error', 'rejected') then
    raise exception 'invalid_status' using errcode = '22023';
  end if;
  update public.ai_usage_logs
     set status = p_status, model = p_model,
         input_tokens = p_input_tokens, output_tokens = p_output_tokens,
         total_tokens = coalesce(p_input_tokens, 0) + coalesce(p_output_tokens, 0),
         latency_ms = p_latency_ms, details = p_details, finished_at = now()
   where id = p_id and profile_id = auth.uid() and status = 'started';
end;
$$;

-- -----------------------------------------------------------------------------
-- Trigger
-- -----------------------------------------------------------------------------
create trigger employee_profiles_touch  before insert or update on public.employee_profiles  for each row execute function public.bigi_touch();
create trigger employee_locations_touch before insert or update on public.employee_locations for each row execute function public.bigi_touch();
create trigger user_permissions_touch   before insert or update on public.user_permissions   for each row execute function public.bigi_touch();
create trigger company_settings_touch   before insert or update on public.company_settings   for each row execute function public.bigi_touch();
create trigger ai_conversations_touch   before insert or update on public.ai_conversations   for each row execute function public.bigi_touch();
create trigger ai_action_proposals_touch before insert or update on public.ai_action_proposals for each row execute function public.bigi_touch();

create trigger employee_profiles_audit  after insert or update or delete on public.employee_profiles  for each row execute function public.bigi_audit_trigger();
create trigger employee_locations_audit after insert or update or delete on public.employee_locations for each row execute function public.bigi_audit_trigger();
create trigger user_permissions_audit   after insert or update or delete on public.user_permissions   for each row execute function public.bigi_audit_trigger();
create trigger company_settings_audit   after insert or update or delete on public.company_settings   for each row execute function public.bigi_audit_trigger();
create trigger ai_action_proposals_audit after insert or update on public.ai_action_proposals for each row execute function public.bigi_audit_trigger();

-- Metadaten bei Vergabe und Entzug von Berechtigungen.
create or replace function public.bigi_user_permissions_defaults()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'INSERT' then
    new.granted_by := coalesce(new.granted_by, auth.uid());
  end if;
  if tg_op = 'UPDATE' and new.revoked_at is not null and old.revoked_at is null then
    new.revoked_by := coalesce(new.revoked_by, auth.uid());
  end if;
  return new;
end;
$$;
create trigger user_permissions_defaults before insert or update on public.user_permissions
  for each row execute function public.bigi_user_permissions_defaults();

-- -----------------------------------------------------------------------------
-- Row Level Security
-- -----------------------------------------------------------------------------
alter table public.employee_profiles    enable row level security;
alter table public.employee_locations   enable row level security;
alter table public.permission_catalog   enable row level security;
alter table public.user_permissions     enable row level security;
alter table public.company_settings     enable row level security;
alter table public.audit_logs           enable row level security;
alter table public.ai_conversations     enable row level security;
alter table public.ai_messages          enable row level security;
alter table public.ai_action_proposals  enable row level security;
alter table public.ai_action_approvals  enable row level security;
alter table public.ai_usage_logs        enable row level security;

-- Admin: volle Kontrolle (audit_logs: nur lesen).
create policy employee_profiles_admin  on public.employee_profiles  for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin());
create policy employee_locations_admin on public.employee_locations for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin());
create policy user_permissions_admin   on public.user_permissions   for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin());
create policy company_settings_admin   on public.company_settings   for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin());
create policy audit_logs_admin_read    on public.audit_logs         for select to authenticated using (public.bigi_is_admin());
create policy ai_usage_admin_read      on public.ai_usage_logs      for select to authenticated using (public.bigi_is_admin());
create policy ai_approvals_admin_read  on public.ai_action_approvals for select to authenticated using (public.bigi_is_admin());

-- Alle: eigene Mitarbeiterkarte, eigene Zuordnungen, eigene Berechtigungen, der Katalog.
create policy employee_profiles_self  on public.employee_profiles  for select to authenticated using (profile_id = auth.uid());
create policy employee_locations_self on public.employee_locations for select to authenticated
  using (employee_id = public.bigi_current_employee_id());
create policy user_permissions_self   on public.user_permissions   for select to authenticated using (profile_id = auth.uid());
create policy permission_catalog_read on public.permission_catalog for select to authenticated using (true);

-- KI-Gespräche: Jede Person sieht nur die eigenen.
create policy ai_conversations_own on public.ai_conversations for all to authenticated
  using (profile_id = auth.uid()) with check (profile_id = auth.uid());
create policy ai_messages_own on public.ai_messages for all to authenticated
  using (exists (select 1 from public.ai_conversations c where c.id = conversation_id and c.profile_id = auth.uid()))
  with check (exists (select 1 from public.ai_conversations c where c.id = conversation_id and c.profile_id = auth.uid()));

-- Vorschläge: lesbar für Eigentümer und Admin; geschrieben nur über RPCs.
create policy ai_action_proposals_read on public.ai_action_proposals for select to authenticated
  using (profile_id = auth.uid() or public.bigi_is_admin());

-- Kein anonymer Zugriff auf irgendetwas, das hier eingeführt wird.
revoke all on public.employee_profiles, public.employee_locations, public.permission_catalog,
              public.user_permissions, public.company_settings, public.audit_logs,
              public.ai_conversations, public.ai_messages, public.ai_action_proposals,
              public.ai_action_approvals, public.ai_usage_logs
  from anon;
revoke insert, update, delete on public.audit_logs, public.ai_usage_logs, public.ai_action_approvals,
                                 public.ai_action_proposals, public.permission_catalog
  from authenticated;

revoke all on function public.bigi_ai_begin_request(text) from public, anon;
revoke all on function public.bigi_ai_end_request(uuid, text, text, int, int, int, jsonb) from public, anon;
grant execute on function public.bigi_ai_begin_request(text) to authenticated;
grant execute on function public.bigi_ai_end_request(uuid, text, text, int, int, int, jsonb) to authenticated;
