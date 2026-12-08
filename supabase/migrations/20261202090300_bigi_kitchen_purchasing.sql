-- =============================================================================
-- BIGI — Migration 04: KI-Koch (Rezepte, Speisekarten, Allergene), Chargen, Bestellungen
--
-- Rezepte, Kosten, Speisekarten und Bestellungen sind der Geschäftsleitung
-- vorbehalten (sie zeigen Einkaufspreise und Margen). product_batches enthält
-- keine Preise und ist für Personal mit warehouse.read am Standort sichtbar.
-- =============================================================================

create table public.recipes (
  id                   uuid primary key default gen_random_uuid(),
  location_id          uuid references public.locations (id) on delete set null,   -- null = beide
  name                 text not null check (length(trim(name)) between 1 and 120),
  kind                 text not null check (kind in ('dish', 'special', 'cocktail', 'dessert', 'preparation', 'drink')),
  portions             numeric(8,2) not null default 1 check (portions > 0),
  description          text,
  commercial_text      text,
  instructions         text,
  selling_price_gross  numeric(12,2) check (selling_price_gross >= 0),
  vat_rate             numeric(5,2) not null default 10 check (vat_rate between 0 and 100),
  status               text not null default 'draft' check (status in ('draft', 'approved', 'archived')),
  source               text not null default 'manual' check (source in ('manual', 'ai')),
  uses_surplus         boolean not null default false,
  approved_by          uuid,
  approved_at          timestamptz,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  created_by           uuid,
  updated_by           uuid
);

create table public.recipe_ingredients (
  id            uuid primary key default gen_random_uuid(),
  recipe_id     uuid not null references public.recipes (id) on delete cascade,
  product_id    uuid references public.products (id) on delete restrict,
  free_text     text,                                     -- Zutat, die nicht im Katalog ist
  quantity      numeric(14,4) not null check (quantity > 0),   -- in der Maßeinheit des Produkts
  unit          text not null,
  waste_pct     numeric(5,2) not null default 0 check (waste_pct between 0 and 95),
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid,
  check (product_id is not null or free_text is not null)
);
create index recipe_ingredients_recipe_idx on public.recipe_ingredients (recipe_id);

create table public.recipe_images (
  id               uuid primary key default gen_random_uuid(),
  recipe_id        uuid not null references public.recipes (id) on delete cascade,
  storage_path     text not null,
  is_ai_generated  boolean not null default true,
  caption          text not null default 'Illustrative KI-Abbildung — kein Foto des servierten Gerichts',
  created_at       timestamptz not null default now(),
  created_by       uuid default auth.uid(),
  check (not is_ai_generated or caption ilike '%illustrativ%')
);

create table public.menu_versions (
  id            uuid primary key default gen_random_uuid(),
  location_id   uuid not null references public.locations (id) on delete restrict,
  name          text not null,
  kind          text not null default 'main' check (kind in ('main', 'specials', 'drinks', 'desserts', 'event')),
  valid_from    date,
  valid_to      date,
  status        text not null default 'draft' check (status in ('draft', 'published', 'archived')),
  published_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  created_by    uuid,
  updated_by    uuid
);

create table public.menu_items (
  id                      uuid primary key default gen_random_uuid(),
  menu_version_id         uuid not null references public.menu_versions (id) on delete cascade,
  recipe_id               uuid references public.recipes (id) on delete set null,
  name                    text not null,
  description             text,
  category                text,
  price_gross             numeric(12,2) check (price_gross >= 0),
  sort_order              integer not null default 0,
  active                  boolean not null default true,
  allergens_verified_by   uuid,
  allergens_verified_at   timestamptz,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now(),
  created_by              uuid,
  updated_by              uuid
);

-- Die 14 Allergene der Verordnung (EU) Nr. 1169/2011, Anhang II.
create table public.menu_item_allergens (
  id            uuid primary key default gen_random_uuid(),
  menu_item_id  uuid not null references public.menu_items (id) on delete cascade,
  allergen      text not null check (allergen in ('gluten', 'krebstiere', 'eier', 'fisch', 'erdnuesse', 'soja', 'milch',
                                                  'schalenfruechte', 'sellerie', 'senf', 'sesam', 'sulfite',
                                                  'lupinen', 'weichtiere')),
  source        text not null default 'manual' check (source in ('manual', 'ai_suggestion')),
  trace_only    boolean not null default false,
  created_at    timestamptz not null default now(),
  created_by    uuid default auth.uid(),
  unique (menu_item_id, allergen)
);

-- Jede Änderung der Allergenliste macht die menschliche Prüfung ungültig.
create or replace function public.bigi_allergens_invalidate()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  update public.menu_items set allergens_verified_by = null, allergens_verified_at = null
   where id = coalesce(new.menu_item_id, old.menu_item_id);
  return null;
end;
$$;
create trigger menu_item_allergens_invalidate after insert or update or delete on public.menu_item_allergens
  for each row execute function public.bigi_allergens_invalidate();

create or replace function public.bigi_verify_allergens(p_menu_item_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  update public.menu_items set allergens_verified_by = auth.uid(), allergens_verified_at = now()
   where id = p_menu_item_id;
end;
$$;

create or replace function public.bigi_publish_menu(p_menu_version_id uuid)
returns void
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_unverified integer;
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  select count(*) into v_unverified from public.menu_items
   where menu_version_id = p_menu_version_id and active and allergens_verified_at is null;
  if v_unverified > 0 then
    raise exception '% Einträge ohne Allergenprüfung durch fachkundiges Personal', v_unverified using errcode = '23514';
  end if;
  update public.menu_versions set status = 'published', published_at = now() where id = p_menu_version_id;
end;
$$;

-- Rezeptkosten: liest die in company_settings ('products.cost_column') konfigurierte
-- Einkaufspreisspalte und passt sich so dem bestehenden products-Schema an.
create or replace function public.bigi_recipe_cost(p_recipe_id uuid)
returns table (recipe_id uuid, cost_total numeric, cost_per_portion numeric, price_net numeric,
               food_cost_pct numeric, missing_prices integer, missing_ingredients text[])
language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_col text := coalesce((select value #>> '{}' from public.company_settings where key = 'products.cost_column'), 'purchase_price');
  v_recipe public.recipes;
  v_total numeric;
  v_missing integer;
  v_missing_names text[];
begin
  if not public.bigi_is_admin() then
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'products' and column_name = v_col) then
    raise exception 'Preisspalte % fehlt in products: company_settings.products.cost_column anpassen', v_col;
  end if;
  select * into v_recipe from public.recipes where id = p_recipe_id;
  if v_recipe.id is null then
    raise exception 'Rezept nicht gefunden' using errcode = 'P0002';
  end if;

  execute format($q$
    select coalesce(sum(ri.quantity / (1 - ri.waste_pct / 100) * p.%1$I), 0),
           count(*) filter (where ri.product_id is null or p.%1$I is null),
           array_agg(coalesce(ri.free_text, ri.product_id::text)) filter (where ri.product_id is null or p.%1$I is null)
      from public.recipe_ingredients ri
      left join public.products p on p.id = ri.product_id
     where ri.recipe_id = $1 $q$, v_col)
    into v_total, v_missing, v_missing_names
    using p_recipe_id;

  recipe_id := p_recipe_id;
  cost_total := round(v_total, 4);
  cost_per_portion := round(v_total / v_recipe.portions, 4);
  -- Food Cost wird auf den NETTO-Verkaufspreis (ohne MwSt.) berechnet
  price_net := case when v_recipe.selling_price_gross is null then null
                    else round(v_recipe.selling_price_gross / (1 + v_recipe.vat_rate / 100), 4) end;
  food_cost_pct := case when price_net is null or price_net = 0 then null
                        else round(cost_per_portion / price_net * 100, 2) end;
  missing_prices := v_missing;
  missing_ingredients := coalesce(v_missing_names, '{}');
  return next;
end;
$$;

-- -----------------------------------------------------------------------------
-- Chargen und Ablaufdaten (ohne Preise)
-- -----------------------------------------------------------------------------
create table public.product_batches (
  id                  uuid primary key default gen_random_uuid(),
  product_id          uuid not null references public.products (id) on delete restrict,
  location_id         uuid not null references public.locations (id) on delete restrict,
  lot_code            text,
  expiry_date         date,
  quantity            numeric(14,3) not null check (quantity >= 0),
  received_at         timestamptz not null default now(),
  source_document_id  uuid,
  status              text not null default 'active' check (status in ('active', 'consumed', 'expired', 'discarded')),
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  created_by          uuid,
  updated_by          uuid
);
create index product_batches_expiry_idx on public.product_batches (location_id, expiry_date) where status = 'active';

create or replace view public.bigi_expiring_batches
with (security_invoker = true) as
select b.id, b.product_id, b.location_id, b.lot_code, b.expiry_date, b.quantity,
       (b.expiry_date - (now() at time zone 'Europe/Rome')::date) as days_left
  from public.product_batches b
 where b.status = 'active' and b.expiry_date is not null
   and b.expiry_date <= (now() at time zone 'Europe/Rome')::date + 7;

-- -----------------------------------------------------------------------------
-- Bestellungen bei Lieferanten
-- -----------------------------------------------------------------------------
create table public.purchase_orders (
  id             uuid primary key default gen_random_uuid(),
  supplier_id    uuid not null references public.suppliers (id) on delete restrict,
  location_id    uuid not null references public.locations (id) on delete restrict,
  status         text not null default 'draft'
                   check (status in ('draft', 'proposed', 'approved', 'sent', 'partially_received', 'received', 'cancelled')),
  source         text not null default 'manual' check (source in ('manual', 'ai', 'reorder')),
  order_date     date,
  expected_date  date,
  notes          text,
  approved_by    uuid,
  approved_at    timestamptz,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  created_by     uuid,
  updated_by     uuid
);

create table public.purchase_order_lines (
  id                 uuid primary key default gen_random_uuid(),
  purchase_order_id  uuid not null references public.purchase_orders (id) on delete cascade,
  product_id         uuid not null references public.products (id) on delete restrict,
  quantity           numeric(14,3) not null check (quantity > 0),
  unit               text not null,
  unit_price         numeric(12,4) check (unit_price >= 0),
  vat_rate           numeric(5,2) check (vat_rate between 0 and 100),
  line_net           numeric(14,2) generated always as (round(quantity * unit_price, 2)) stored,
  received_quantity  numeric(14,3) not null default 0 check (received_quantity >= 0),
  note               text,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  created_by         uuid,
  updated_by         uuid,
  unique (purchase_order_id, product_id)
);

-- -----------------------------------------------------------------------------
-- Trigger + RLS
-- -----------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['recipes', 'recipe_ingredients', 'menu_versions', 'menu_items', 'product_batches',
                           'purchase_orders', 'purchase_order_lines'] loop
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.bigi_touch()', t || '_touch', t);
  end loop;
  foreach t in array array['recipes', 'menu_versions', 'menu_items', 'product_batches', 'purchase_orders', 'purchase_order_lines'] loop
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function public.bigi_audit_trigger()', t || '_audit', t);
  end loop;
  foreach t in array array['recipes', 'recipe_ingredients', 'recipe_images', 'menu_versions', 'menu_items',
                           'menu_item_allergens', 'product_batches', 'purchase_orders', 'purchase_order_lines'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.bigi_is_admin()) with check (public.bigi_is_admin())', t || '_admin', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end;
$$;

create policy product_batches_staff_read on public.product_batches for select to authenticated
  using (public.bigi_has_permission('warehouse.read', location_id));
create policy product_batches_staff_insert on public.product_batches for insert to authenticated
  with check (public.bigi_has_permission('warehouse.load', location_id));

do $$
declare
  f text;
begin
  foreach f in array array[
    'public.bigi_verify_allergens(uuid)',
    'public.bigi_publish_menu(uuid)',
    'public.bigi_recipe_cost(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;
