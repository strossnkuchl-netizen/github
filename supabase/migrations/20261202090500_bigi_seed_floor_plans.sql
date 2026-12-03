-- =============================================================================
-- BIGI — Migration 06: initial floor plans (47 tables)
--
--   Bistro by Backificio: 20 tables (8 indoor I1–I8, 12 outdoor E1–E12)
--   Gigis:                27 tables (9 indoor S1–S4, S6–S10; 18 outdoor F1–F3,
--                         Garten 1–7, Passer 1–8). There is no S5.
--
-- Locations are matched by name in the existing `locations` table. If a
-- location is not found (or is ambiguous) it is skipped with a NOTICE and can
-- be seeded later with: select bigi_seed_floor_plan('<location uuid>', 'bistro' | 'gigis');
-- Seats, sizes and coordinates are an editable starting point: every table is
-- a database row and can be moved, rotated, resized or renamed in the editor.
-- =============================================================================

create or replace function public.bigi_seed_floor_plan(p_location uuid, p_layout text)
returns integer
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_version uuid;
  v_area    uuid;
  v_table   uuid;
  v_count   integer := 0;
  r         record;
begin
  if auth.uid() is not null and not public.bigi_is_admin() then
    raise exception 'Permesso negato' using errcode = '42501';
  end if;
  if p_layout not in ('bistro', 'gigis') then
    raise exception 'Layout sconosciuto: %', p_layout;
  end if;
  if exists (select 1 from public.restaurant_tables where location_id = p_location) then
    raise notice 'Locale % ha già dei tavoli: seed saltato', p_location;
    return 0;
  end if;

  insert into public.floor_plan_versions (location_id, name, season, is_active, canvas_width, canvas_height, notes)
  values (p_location, 'Configurazione iniziale', 'all', true, 1000,
          case p_layout when 'bistro' then 700 else 800 end,
          'Generata automaticamente dalle specifiche: verificare orientamento e capienze nell''editor')
  returning id into v_version;

  -- area, code, display number, shape, seats, x, y, w, h, sort order
  create temporary table seed_rows (
    area text, kind text, area_sort int, code text, display text, shape text, seats int,
    x numeric, y numeric, w numeric, h numeric) on commit drop;

  if p_layout = 'bistro' then
    insert into seed_rows values
      -- Sala interna (vista dall'ingresso verso il bancone)
      ('Sala interna', 'indoor', 1, 'I1', '1', 'square', 4, 250, 110, 70, 70),
      ('Sala interna', 'indoor', 1, 'I2', '2', 'square', 4, 250, 200, 70, 70),
      ('Sala interna', 'indoor', 1, 'I3', '3', 'square', 4, 250, 290, 70, 70),
      ('Sala interna', 'indoor', 1, 'I4', '4', 'square', 4, 250, 380, 70, 70),
      ('Sala interna', 'indoor', 1, 'I5', '5', 'square', 4, 680, 380, 70, 70),
      ('Sala interna', 'indoor', 1, 'I6', '6', 'square', 4, 680, 290, 70, 70),
      ('Sala interna', 'indoor', 1, 'I7', '7', 'square', 4, 680, 200, 70, 70),
      ('Sala interna', 'indoor', 1, 'I8', '8', 'square', 4, 680, 110, 70, 70),
      -- Esterno: due tavoli alti e, di fronte, una fila continua E3–E12
      ('Esterno', 'outdoor', 2, 'E1', '1', 'high', 4, 150, 520, 55, 55),
      ('Esterno', 'outdoor', 2, 'E2', '2', 'high', 4, 260, 520, 55, 55);
    insert into seed_rows
      select 'Esterno', 'outdoor', 2, 'E' || n, n::text, 'square', 4, 60 + (n - 3) * 88, 620, 70, 60
        from generate_series(3, 12) n;

    insert into public.floor_plan_elements (version_id, element_type, label, x, y, width, height) values
      (v_version, 'counter',  'BANCONE',  380,  20, 240, 50),
      (v_version, 'entrance', 'INGRESSO', 440, 450, 120, 30),
      (v_version, 'label',    'ESTERNO',   40, 480, 120, 24);
  else
    insert into seed_rows values
      -- Prima sala
      ('Prima sala', 'indoor', 1, 'S1', '1', 'square', 4,  90, 260, 70, 70),
      ('Prima sala', 'indoor', 1, 'S2', '2', 'square', 4, 320, 260, 70, 70),
      ('Prima sala', 'indoor', 1, 'S3', '3', 'square', 4, 170, 160, 70, 70),
      ('Prima sala', 'indoor', 1, 'S4', '4', 'square', 4, 170,  60, 70, 70),
      -- Seconda sala
      ('Seconda sala', 'indoor', 2, 'S6',  '6',  'long',      10, 530,  40, 300, 60),
      ('Seconda sala', 'indoor', 2, 'S7',  '7',  'round',      6, 530, 170,  80, 80),
      ('Seconda sala', 'indoor', 2, 'S8',  '8',  'rectangle',  4, 650, 160,  60, 100),
      ('Seconda sala', 'indoor', 2, 'S9',  '9',  'rectangle',  4, 750, 160,  60, 100),
      ('Seconda sala', 'indoor', 2, 'S10', '10', 'rectangle',  4, 850, 160,  60, 100),
      -- Esterno, prima fila: F3 — F2 — INGRESSO — F1
      ('Esterno fronte', 'outdoor', 3, 'F3', '3', 'square', 4, 100, 430, 70, 70),
      ('Esterno fronte', 'outdoor', 3, 'F2', '2', 'square', 4, 250, 430, 70, 70),
      ('Esterno fronte', 'outdoor', 3, 'F1', '1', 'square', 4, 560, 430, 70, 70);
    insert into seed_rows
      select 'Garten', 'outdoor', 4, 'Garten ' || n, n::text, 'square', 4, 40 + (n - 1) * 135, 550, 80, 70
        from generate_series(1, 7) n;
    insert into seed_rows
      select 'Passer', 'outdoor', 5, 'Passer ' || n, n::text, 'square', 4, 30 + (n - 1) * 118, 680, 80, 70
        from generate_series(1, 8) n;

    insert into public.floor_plan_elements (version_id, element_type, label, x, y, width, height, rotation) values
      (v_version, 'counter',  'BANCONE',            30,  50,  45, 190, 0),
      (v_version, 'entrance', 'INGRESSO',          390, 445, 120,  30, 0),
      (v_version, 'passage',  'PASSAGGIO SALA 1',  530, 300, 380,  30, 0),
      (v_version, 'wall',     null,                470,   0,  10, 360, 0);
  end if;

  for r in select distinct area, kind, area_sort from seed_rows order by area_sort loop
    insert into public.restaurant_areas (location_id, name, kind, sort_order)
    values (p_location, r.area, r.kind, r.area_sort)
    on conflict (location_id, name) do update set kind = excluded.kind;
  end loop;

  for r in select * from seed_rows order by area_sort, code loop
    select id into v_area from public.restaurant_areas where location_id = p_location and name = r.area;
    insert into public.restaurant_tables (location_id, area_id, code, display_number, shape, seats)
    values (p_location, v_area, r.code, r.display, r.shape, r.seats)
    returning id into v_table;
    insert into public.floor_plan_elements (version_id, element_type, table_id, area_id, label, x, y, width, height)
    values (v_version, 'table', v_table, v_area, r.code, r.x, r.y, r.w, r.h);
    v_count := v_count + 1;
  end loop;

  drop table seed_rows;
  return v_count;
end;
$$;
revoke all on function public.bigi_seed_floor_plan(uuid, text) from public, anon;
grant execute on function public.bigi_seed_floor_plan(uuid, text) to authenticated;

do $$
declare
  v_ids uuid[];
  v_n   integer;
begin
  if not exists (select 1 from information_schema.columns
                  where table_schema = 'public' and table_name = 'locations' and column_name = 'name') then
    raise notice 'locations.name non presente: eseguire bigi_seed_floor_plan() manualmente';
    return;
  end if;
  select array_agg(id) into v_ids from public.locations
   where name::text ilike '%bistro%' or name::text ilike '%backificio%';
  if cardinality(v_ids) = 1 then
    v_n := public.bigi_seed_floor_plan(v_ids[1], 'bistro');
    raise notice 'Bistro by Backificio: % tavoli creati', v_n;
  else
    raise notice 'Bistro by Backificio non identificato univocamente (% risultati): seed saltato', coalesce(cardinality(v_ids), 0);
  end if;

  select array_agg(id) into v_ids from public.locations where name::text ilike '%gigi%';
  if cardinality(v_ids) = 1 then
    v_n := public.bigi_seed_floor_plan(v_ids[1], 'gigis');
    raise notice 'Gigis: % tavoli creati', v_n;
  else
    raise notice 'Gigis non identificato univocamente (% risultati): seed saltato', coalesce(cardinality(v_ids), 0);
  end if;
end;
$$;
