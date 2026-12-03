# Inventario dello schema esistente (prima di ogni intervento)

Il blueprint (§32) richiede di inventariare tabelle, funzioni, policy RLS, Edge Functions e migrazioni
**prima** di modificare il progetto. Questo repository non contiene ancora lo schema già in produzione:
le migrazioni BIGI sono state scritte per agganciarsi ad esso in modo additivo.

## Procedura

1. **Backup** del progetto (Dashboard → Database → Backups, oppure `supabase db dump`; vedi DISTRIBUZIONE.md).
2. Eseguire `supabase/inventory/schema_inventory.sql` nel SQL Editor (sola lettura).
3. Versionare lo schema remoto come baseline:
   ```bash
   supabase link --project-ref <project-ref>
   supabase db pull            # crea supabase/migrations/<timestamp>_remote_schema.sql
   ```
   Rinominare il file con un timestamp **precedente** a `20261202090000` così che la baseline venga prima delle migrazioni BIGI.
4. Verificare la checklist sottostante e annotare le risposte in `docs/inventory/<data>.md`.
5. Applicare le migrazioni su un **branch/progetto di sviluppo** (`supabase db push` verso staging), poi in produzione.

## Checklist delle ipotesi

Le migrazioni si fermano da sole (blocco *preflight*) se le prime due non sono vere.

| # | Ipotesi | Dove si usa | Se diversa |
|---|---|---|---|
| 1 | `profiles.id`, `locations.id`, `products.id`, `suppliers.id` sono `uuid` | chiavi esterne di tutte le nuove tabelle | adattare i tipi delle FK |
| 2 | `profiles.role` vale `'admin'` per la direzione | `bigi_is_admin()` | adattare la funzione |
| 3 | nessuna delle ~40 nuove tabelle esiste già (elenco nella query 18) | preflight | riconciliare e rimuovere dalla migrazione |
| 4 | la colonna del prezzo d'acquisto in `products` si chiama `purchase_price` | `bigi_recipe_cost` | aggiornare `company_settings.products.cost_column` (nessuna modifica al codice) |
| 5 | `locations.name` contiene "Bistro"/"Backificio" e "Gigi" | seed delle planimetrie | eseguire `select bigi_seed_floor_plan('<uuid>', 'bistro' \| 'gigis')` |
| 6 | firme di `move_stock` / `apply_stock_movement` | azione AI `stock_movement` (non ancora collegata) | implementare il ramo in `bigi_execute_action` |
| 7 | le viste `stock_alerts`, `inventory_dashboard`, … usano `security_invoker` o sono riservate | dashboard e strumenti AI | vedi SICUREZZA.md, "Viste esistenti" |
| 8 | come i dipendenti sono legati ai locali oggi (es. `profiles.location_id`) | `employee_locations` | migrare i dati esistenti in `employee_locations` |
| 9 | bucket di Storage dei documenti è privato con policy per ruolo | BIGI Vision | correggere prima di aprire l'upload ai dipendenti |

## Collegamento dati esistenti → nuovi moduli

Dopo l'applicazione, per ogni dipendente che usa l'app:

```sql
insert into employee_profiles (profile_id, first_name, last_name) values ('<auth user uuid>', 'Nome', 'Cognome') returning id;
insert into employee_locations (employee_id, location_id, is_primary) values ('<employee id>', '<location id>', true);
-- permessi iniziali del blueprint (§4.3)
insert into user_permissions (profile_id, permission, location_id)
select '<auth user uuid>', code, null from permission_catalog where default_for_employees;
```
