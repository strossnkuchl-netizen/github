-- Minimal stand-in for a Supabase project, used ONLY by the local test runner
-- (scripts/test-db.sh) on a plain PostgreSQL. Never apply this to Supabase.
--
-- It reproduces: roles anon/authenticated/service_role, auth.uid() reading the
-- JWT claim, and the EXISTING BIGI tables the new migrations build on, with
-- the minimum columns those migrations rely on.

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end;
$$;

create schema if not exists auth;
create table if not exists auth.users (id uuid primary key, email text);

create or replace function auth.uid() returns uuid
language sql stable as $$
  select nullif(coalesce(current_setting('request.jwt.claim.sub', true),
                         current_setting('request.jwt.claims', true)::jsonb ->> 'sub'), '')::uuid;
$$;

grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

-- Existing BIGI tables (shape reduced to what the new migrations reference).
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  role text not null default 'employee' check (role in ('admin', 'employee'))
);
create table public.locations (id uuid primary key default gen_random_uuid(), name text not null);
create table public.suppliers (id uuid primary key default gen_random_uuid(), name text not null);
create table public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  unit text not null default 'pz',
  purchase_price numeric(12,4)
);

alter table public.profiles enable row level security;
create policy profiles_self on public.profiles for select to authenticated using (id = auth.uid());
create policy profiles_self_update on public.profiles for update to authenticated using (id = auth.uid());

-- Supabase grants table privileges to API roles by default; RLS does the filtering.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
