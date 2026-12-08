-- =============================================================================
-- BIGI — Migration 06: erste Tischpläne (47 Tische)
--
--   Bistro by Backificio: 20 Tische (8 innen I1–I8, 12 außen E1–E12)
--   Gigis:                27 Tische (9 innen S1–S4, S6–S10; 18 außen F1–F3,
--                         Garten 1–7, Passer 1–8). Einen Tisch S5 gibt es nicht.
--
-- Standorte werden über den Namen in der bestehenden Tabelle `locations` gefunden.
-- Wird ein Standort nicht (oder nicht eindeutig) gefunden, wird er mit einem NOTICE
-- übersprungen und kann später angelegt werden: select bigi_seed_floor_plan('<location uuid>', 'bistro' | 'gigis');
-- Plätze, Größen und Koordinaten sind ein bearbeitbarer Ausgangspunkt: Jeder Tisch ist
-- eine Datenbankzeile und kann im Editor verschoben, gedreht, skaliert oder umbenannt werden.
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
    raise exception 'Zugriff verweigert' using errcode = '42501';
  end if;
  if p_layout not in ('bistro', 'gigis') then
    raise exception 'Unbekanntes Layout: %', p_layout;
  end if;
  if exists (select 1 from public.restaurant_tables where location_id = p_location) then
    raise notice 'Standort % hat bereits Tische: Seed übersprungen', p_location;
    return 0;
  end if;

  insert into public.floor_plan_versions (location_id, name, season, is_active, canvas_width, canvas_height, notes)
  values (p_location, 'Ausgangskonfiguration', 'all', true, 1000,
          case p_layout when 'bistro' then 700 else 800 end,
          'Automatisch aus den Vorgaben erzeugt: Ausrichtung und Platzzahlen im Editor prüfen')
  returning id into v_version;

  -- Bereich, Art, Reihenfolge, Code, Anzeigenummer, Form, Plätze, x, y, B, H
  create temporary table seed_rows (
    area text, kind text, area_sort int, code text, display text, shape text, seats int,
    x numeric, y numeric, w numeric, h numeric) on commit drop;

  if p_layout = 'bistro' then
    insert into seed_rows values
      -- Innenraum (vom Eingang zur Theke gesehen)
      ('Innenraum', 'indoor', 1, 'I1', '1', 'square', 4, 250, 110, 70, 70),
      ('Innenraum', 'indoor', 1, 'I2', '2', 'square', 4, 250, 200, 70, 70),
      ('Innenraum', 'indoor', 1, 'I3', '3', 'square', 4, 250, 290, 70, 70),
      ('Innenraum', 'indoor', 1, 'I4', '4', 'square', 4, 250, 380, 70, 70),
      ('Innenraum', 'indoor', 1, 'I5', '5', 'square', 4, 680, 380, 70, 70),
      ('Innenraum', 'indoor', 1, 'I6', '6', 'square', 4, 680, 290, 70, 70),
      ('Innenraum', 'indoor', 1, 'I7', '7', 'square', 4, 680, 200, 70, 70),
      ('Innenraum', 'indoor', 1, 'I8', '8', 'square', 4, 680, 110, 70, 70),
      -- Außenbereich: zwei Stehtische und gegenüber eine durchgehende Reihe E3–E12
      ('Außenbereich', 'outdoor', 2, 'E1', '1', 'high', 4, 150, 520, 55, 55),
      ('Außenbereich', 'outdoor', 2, 'E2', '2', 'high', 4, 260, 520, 55, 55);
    insert into seed_rows
      select 'Außenbereich', 'outdoor', 2, 'E' || n, n::text, 'square', 4, 60 + (n - 3) * 88, 620, 70, 60
        from generate_series(3, 12) n;

    insert into public.floor_plan_elements (version_id, element_type, label, x, y, width, height) values
      (v_version, 'counter',  'THEKE',  380,  20, 240, 50),
      (v_version, 'entrance', 'EINGANG', 440, 450, 120, 30),
      (v_version, 'label',    'AUSSEN',   40, 480, 120, 24);
  else
    insert into seed_rows values
      -- Erster Saal
      ('Erster Saal', 'indoor', 1, 'S1', '1', 'square', 4,  90, 260, 70, 70),
      ('Erster Saal', 'indoor', 1, 'S2', '2', 'square', 4, 320, 260, 70, 70),
      ('Erster Saal', 'indoor', 1, 'S3', '3', 'square', 4, 170, 160, 70, 70),
      ('Erster Saal', 'indoor', 1, 'S4', '4', 'square', 4, 170,  60, 70, 70),
      -- Zweiter Saal
      ('Zweiter Saal', 'indoor', 2, 'S6',  '6',  'long',      10, 530,  40, 300, 60),
      ('Zweiter Saal', 'indoor', 2, 'S7',  '7',  'round',      6, 530, 170,  80, 80),
      ('Zweiter Saal', 'indoor', 2, 'S8',  '8',  'rectangle',  4, 650, 160,  60, 100),
      ('Zweiter Saal', 'indoor', 2, 'S9',  '9',  'rectangle',  4, 750, 160,  60, 100),
      ('Zweiter Saal', 'indoor', 2, 'S10', '10', 'rectangle',  4, 850, 160,  60, 100),
      -- Außenbereich, erste Reihe: F3 — F2 — EINGANG — F1
      ('Außenbereich vorne', 'outdoor', 3, 'F3', '3', 'square', 4, 100, 430, 70, 70),
      ('Außenbereich vorne', 'outdoor', 3, 'F2', '2', 'square', 4, 250, 430, 70, 70),
      ('Außenbereich vorne', 'outdoor', 3, 'F1', '1', 'square', 4, 560, 430, 70, 70);
    insert into seed_rows
      select 'Garten', 'outdoor', 4, 'Garten ' || n, n::text, 'square', 4, 40 + (n - 1) * 135, 550, 80, 70
        from generate_series(1, 7) n;
    insert into seed_rows
      select 'Passer', 'outdoor', 5, 'Passer ' || n, n::text, 'square', 4, 30 + (n - 1) * 118, 680, 80, 70
        from generate_series(1, 8) n;

    insert into public.floor_plan_elements (version_id, element_type, label, x, y, width, height, rotation) values
      (v_version, 'counter',  'THEKE',            30,  50,  45, 190, 0),
      (v_version, 'entrance', 'EINGANG',          390, 445, 120,  30, 0),
      (v_version, 'passage',  'DURCHGANG SAAL 1',  530, 300, 380,  30, 0),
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
    raise notice 'locations.name fehlt: bigi_seed_floor_plan() manuell ausführen';
    return;
  end if;
  select array_agg(id) into v_ids from public.locations
   where name::text ilike '%bistro%' or name::text ilike '%backificio%';
  if cardinality(v_ids) = 1 then
    v_n := public.bigi_seed_floor_plan(v_ids[1], 'bistro');
    raise notice 'Bistro by Backificio: % Tische angelegt', v_n;
  else
    raise notice 'Bistro by Backificio nicht eindeutig gefunden (% Treffer): Seed übersprungen', coalesce(cardinality(v_ids), 0);
  end if;

  select array_agg(id) into v_ids from public.locations where name::text ilike '%gigi%';
  if cardinality(v_ids) = 1 then
    v_n := public.bigi_seed_floor_plan(v_ids[1], 'gigis');
    raise notice 'Gigis: % Tische angelegt', v_n;
  else
    raise notice 'Gigis nicht eindeutig gefunden (% Treffer): Seed übersprungen', coalesce(cardinality(v_ids), 0);
  end if;
end;
$$;
