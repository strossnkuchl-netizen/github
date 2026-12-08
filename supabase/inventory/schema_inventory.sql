-- =============================================================================
-- BIGI — Inventur des bestehenden Schemas (nur lesend)
--
-- Im SQL-Editor des Supabase-Projekts "bistro-business-control-ai" ausführen,
-- BEVOR die BIGI-Migrationen eingespielt werden (Blueprint §32). Ändert nichts.
-- Ausgabe in docs/inventory/<datum>.md speichern und prüfen:
--   * die id-Typen von profiles / locations / products / suppliers (müssen uuid sein);
--   * die Werte von profiles.role ('admin' / 'employee');
--   * die Einkaufspreisspalte in products (company_settings.products.cost_column);
--   * die Signaturen von move_stock / apply_stock_movement (zur Anbindung der KI-Lageraktionen);
--   * dass keine der neuen Tabellen bereits existiert.
-- Alternativ: `supabase db pull`, um das entfernte Schema als Ausgangsbasis zu versionieren.
-- =============================================================================

-- 1. Tabellen und Views mit geschätzter Zeilenzahl und RLS-Status
select c.relname as name,
       case c.relkind when 'r' then 'table' when 'v' then 'view' when 'm' then 'matview' when 'p' then 'partitioned' end as kind,
       c.reltuples::bigint as est_rows,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'v', 'm', 'p')
 order by kind, name;

-- 2. Spalten
select table_name, ordinal_position, column_name, data_type, udt_name, is_nullable, column_default
  from information_schema.columns
 where table_schema = 'public'
 order by table_name, ordinal_position;

-- 3. Constraints (PK, FK, UNIQUE, CHECK, EXCLUDE)
select conrelid::regclass as table_name, conname, contype, pg_get_constraintdef(oid) as definition
  from pg_constraint
 where connamespace = 'public'::regnamespace
 order by conrelid::regclass::text, contype, conname;

-- 4. Indizes
select tablename, indexname, indexdef from pg_indexes where schemaname = 'public' order by tablename, indexname;

-- 5. Funktionen / RPCs mit Signatur, Sicherheit und search_path
select p.proname as function_name,
       pg_get_function_identity_arguments(p.oid) as arguments,
       pg_get_function_result(p.oid) as returns,
       case when p.prosecdef then 'SECURITY DEFINER' else 'INVOKER' end as security,
       p.proconfig as config,
       l.lanname as language
  from pg_proc p
  join pg_language l on l.oid = p.prolang
 where p.pronamespace = 'public'::regnamespace
 order by p.proname;

-- 6. Ausführungsrechte der Funktionen (wer darf was über die API aufrufen)
select routine_name, grantee, privilege_type
  from information_schema.routine_privileges
 where routine_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC')
 order by routine_name, grantee;

-- 7. RLS-Policies
select tablename, policyname, permissive, roles, cmd, qual, with_check
  from pg_policies where schemaname = 'public' order by tablename, policyname;

-- 8. Tabellen ohne RLS (zu korrigieren: über die API erreichbar)
select c.relname from pg_class c
 where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity;

-- 9. Trigger
select event_object_table as table_name, trigger_name, action_timing, event_manipulation, action_statement
  from information_schema.triggers where trigger_schema = 'public'
 order by table_name, trigger_name;

-- 10. Definition der Views (stock_alerts, inventory_dashboard, monthly_income_statement, ...)
select viewname, definition from pg_views where schemaname = 'public' order by viewname;

-- 11. Views: security_invoker aktiv? (Views ohne security_invoker ignorieren die RLS des Aufrufers)
select c.relname as view_name, coalesce(c.reloptions::text, '') as options
  from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'
 order by 1;

-- 12. Tabellenrechte der API-Rollen
select table_name, grantee, string_agg(privilege_type, ', ' order by privilege_type) as privileges
  from information_schema.role_table_grants
 where table_schema = 'public' and grantee in ('anon', 'authenticated')
 group by table_name, grantee order by table_name, grantee;

-- 13. Storage-Buckets und Policies
select id, name, public, file_size_limit, allowed_mime_types from storage.buckets order by name;
select policyname, cmd, roles, qual, with_check from pg_policies where schemaname = 'storage' order by policyname;

-- 14. Erweiterungen
select extname, extversion from pg_extension order by extname;

-- 15. Von der CLI registrierte Migrationen (falls verwendet)
select version, name from supabase_migrations.schema_migrations order by version;

-- 16. Vorhandene Rollenwerte
select role::text, count(*) from public.profiles group by 1;

-- 17. Standorte (für den Tischplan-Seed)
select * from public.locations;

-- 18. Kollisionen mit den von den BIGI-Migrationen eingeführten Tabellen
select table_name from information_schema.tables
 where table_schema = 'public' and table_name in (
   'permission_catalog', 'user_permissions', 'employee_profiles', 'employee_locations', 'company_settings',
   'audit_logs', 'ai_conversations', 'ai_messages', 'ai_action_proposals', 'ai_action_approvals', 'ai_usage_logs',
   'restaurant_areas', 'restaurant_tables', 'floor_plan_versions', 'floor_plan_elements', 'customers',
   'customer_preferences', 'customer_table_preferences', 'customer_vip_status', 'customer_visits', 'reservations',
   'reservation_tables', 'reservation_events', 'employee_contracts', 'employee_availability', 'employee_absences',
   'weekly_staff_plans', 'weekly_staff_plan_targets', 'employee_shifts', 'employee_shift_breaks', 'recipes',
   'recipe_ingredients', 'recipe_images', 'menu_versions', 'menu_items', 'menu_item_allergens', 'product_batches',
   'purchase_orders', 'purchase_order_lines');
