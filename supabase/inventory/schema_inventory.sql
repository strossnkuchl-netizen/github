-- =============================================================================
-- BIGI — Inventario dello schema esistente (sola lettura)
--
-- Eseguire nel SQL Editor del progetto Supabase "bistro-business-control-ai"
-- PRIMA di applicare le migrazioni BIGI (blueprint §32). Non modifica nulla.
-- Salvare l'output in docs/inventory/<data>.md e verificare:
--   * i tipi degli id di profiles / locations / products / suppliers (devono essere uuid);
--   * i valori di profiles.role ('admin' / 'employee');
--   * la colonna del prezzo di acquisto in products (company_settings.products.cost_column);
--   * le firme di move_stock / apply_stock_movement (per collegare le azioni AI di magazzino);
--   * che nessuna delle tabelle nuove esista già.
-- In alternativa: `supabase db pull` per versionare lo schema remoto come baseline.
-- =============================================================================

-- 1. Tabelle e viste con numero di righe stimato e stato RLS
select c.relname as name,
       case c.relkind when 'r' then 'table' when 'v' then 'view' when 'm' then 'matview' when 'p' then 'partitioned' end as kind,
       c.reltuples::bigint as est_rows,
       c.relrowsecurity as rls_enabled,
       c.relforcerowsecurity as rls_forced
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'v', 'm', 'p')
 order by kind, name;

-- 2. Colonne
select table_name, ordinal_position, column_name, data_type, udt_name, is_nullable, column_default
  from information_schema.columns
 where table_schema = 'public'
 order by table_name, ordinal_position;

-- 3. Vincoli (PK, FK, UNIQUE, CHECK, EXCLUDE)
select conrelid::regclass as table_name, conname, contype, pg_get_constraintdef(oid) as definition
  from pg_constraint
 where connamespace = 'public'::regnamespace
 order by conrelid::regclass::text, contype, conname;

-- 4. Indici
select tablename, indexname, indexdef from pg_indexes where schemaname = 'public' order by tablename, indexname;

-- 5. Funzioni / RPC con firma, sicurezza e search_path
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

-- 6. Grant di esecuzione sulle funzioni (chi può chiamare cosa via API)
select routine_name, grantee, privilege_type
  from information_schema.routine_privileges
 where routine_schema = 'public' and grantee in ('anon', 'authenticated', 'service_role', 'PUBLIC')
 order by routine_name, grantee;

-- 7. Policy RLS
select tablename, policyname, permissive, roles, cmd, qual, with_check
  from pg_policies where schemaname = 'public' order by tablename, policyname;

-- 8. Tabelle con RLS disattivata (da correggere: esposte via API)
select c.relname from pg_class c
 where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity;

-- 9. Trigger
select event_object_table as table_name, trigger_name, action_timing, event_manipulation, action_statement
  from information_schema.triggers where trigger_schema = 'public'
 order by table_name, trigger_name;

-- 10. Definizione delle viste (stock_alerts, inventory_dashboard, monthly_income_statement, ...)
select viewname, definition from pg_views where schemaname = 'public' order by viewname;

-- 11. Viste: security_invoker attivo? (le viste senza security_invoker ignorano la RLS del chiamante)
select c.relname as view_name, coalesce(c.reloptions::text, '') as options
  from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'
 order by 1;

-- 12. Privilegi di tabella per i ruoli API
select table_name, grantee, string_agg(privilege_type, ', ' order by privilege_type) as privileges
  from information_schema.role_table_grants
 where table_schema = 'public' and grantee in ('anon', 'authenticated')
 group by table_name, grantee order by table_name, grantee;

-- 13. Bucket di Storage e policy
select id, name, public, file_size_limit, allowed_mime_types from storage.buckets order by name;
select policyname, cmd, roles, qual, with_check from pg_policies where schemaname = 'storage' order by policyname;

-- 14. Estensioni
select extname, extversion from pg_extension order by extname;

-- 15. Migrazioni registrate dalla CLI (se usata)
select version, name from supabase_migrations.schema_migrations order by version;

-- 16. Valori di ruolo presenti
select role::text, count(*) from public.profiles group by 1;

-- 17. Locali (per il seed delle planimetrie)
select * from public.locations;

-- 18. Collisioni con le tabelle introdotte dalle migrazioni BIGI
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
