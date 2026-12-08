-- Minimaler Ersatz für ein Supabase-Projekt, NUR für den lokalen Testlauf
-- (scripts/test-db.sh) auf einem einfachen PostgreSQL. Niemals auf Supabase anwenden.
--
-- Nachgebildet werden: Rollen anon/authenticated/service_role, auth.uid() aus dem
-- JWT-Claim und die BESTEHENDEN BIGI-Tabellen, auf denen die neuen Migrationen aufbauen,
-- mit den minimal nötigen Spalten.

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

-- Bestehende BIGI-Tabellen (reduziert auf das, was die neuen Migrationen verwenden).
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
  unit text not null default 'stk',
  purchase_price numeric(12,4)
);

alter table public.profiles enable row level security;
create policy profiles_self on public.profiles for select to authenticated using (id = auth.uid());
create policy profiles_self_update on public.profiles for update to authenticated using (id = auth.uid());

-- Supabase vergibt Tabellenrechte standardmäßig an die API-Rollen; RLS filtert.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
grant all on all tables in schema public to anon, authenticated, service_role;
