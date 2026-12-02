# Architettura

```
iPhone (Comando Rapido) ─┐
PWA (React/Vite)  ───────┼──► Supabase Auth (JWT) ──► Edge Functions ──► OpenAI Responses API
                         │                                │  (JWT utente)
                         └──► PostgREST / RPC ────────────┴──► PostgreSQL (RLS, RPC, trigger, audit)
```

Flusso logico (blueprint §2.3): utente → app → autenticazione → controllo autorizzazioni → Edge Function → database/AI → validazione → risposta.

## Scelte principali

| Tema | Scelta | Motivo |
|---|---|---|
| Accesso ai dati dalle Edge Functions | client Supabase creato con il **JWT dell'utente**, mai con la service key | la RLS si applica anche all'AI (§31.18) |
| Scritture complesse | RPC `SECURITY DEFINER` con `search_path` fisso e controlli espliciti (`bigi_has_permission`) | transazionalità e regole in un solo punto |
| Scritture semplici (CRUD direzione) | tabelle con RLS | meno codice, stessa sicurezza |
| Permessi | `permission_catalog` (solo capacità **non finanziarie**) + `user_permissions` per locale, con scadenza e revoca | §4.1 permessi granulari, §4.3 |
| Locali | `employee_profiles` + `employee_locations`; tutte le policy filtrano per `location_id` | gestione separata e congiunta (§31.13) |
| Audit | trigger generico `bigi_audit_trigger` → `audit_logs` append-only; origine `ai` impostata dal motore azioni | §23 |
| AI che modifica dati | `bigi_propose_action` → conferma umana → `bigi_decide_action` (lock di riga, esecuzione una sola volta, rollback in caso di errore) | §6.3 passi 9–12 |
| Prenotazioni | `reservation_tables.period tstzrange` + `EXCLUDE USING gist` | nessuna sovrapposizione anche con richieste concorrenti (testato con 12 sessioni parallele) |
| Planimetrie | identità del tavolo (`restaurant_tables`) separata dalla posizione (`floor_plan_elements` per versione) | configurazioni stagionali e ripristino senza perdere storico |
| Turni | `timestamptz` + `work_date` locale; validatore deterministico SQL; approvazione bloccata se ci sono errori | turni notturni/spezzati; l'AI non è l'unico controllo (§21.4) |
| Fuso orario | tutto in `timestamptz`, presentazione e calcoli di giornata in `Europe/Rome` | §5.3 |

## Moduli e tabelle

| Modulo | Tabelle | RPC principali |
|---|---|---|
| Sicurezza | permission_catalog, user_permissions, employee_profiles, employee_locations, company_settings, audit_logs | bigi_is_admin, bigi_has_location, bigi_has_permission, bigi_my_access |
| AI | ai_conversations, ai_messages, ai_action_proposals, ai_action_approvals, ai_usage_logs | bigi_ai_begin_request / end_request (rate limit), bigi_propose_action, bigi_decide_action |
| Planimetrie | restaurant_areas, restaurant_tables, floor_plan_versions, floor_plan_elements | bigi_floor_status, bigi_activate_floor_plan, bigi_clone_floor_plan, bigi_seed_floor_plan |
| Guest | customers, customer_preferences, customer_table_preferences, customer_vip_status, customer_visits | bigi_anonymize_customer |
| Prenotazioni | reservations, reservation_tables, reservation_events | bigi_find_available_tables, bigi_create_reservation, bigi_cancel_reservation |
| Staff | employee_contracts, employee_availability, employee_absences, weekly_staff_plans, weekly_staff_plan_targets, employee_shifts, employee_shift_breaks | bigi_validate_staff_plan, bigi_set_staff_plan_status_rpc, bigi_clone_staff_plan, bigi_my_shifts |
| AI Chef / acquisti | recipes, recipe_ingredients, recipe_images, menu_versions, menu_items, menu_item_allergens, product_batches, purchase_orders, purchase_order_lines | bigi_recipe_cost, bigi_verify_allergens, bigi_publish_menu; vista bigi_expiring_batches |

Nomi rispetto al blueprint §5.2: `employee_permissions` **non** è stata creata (sarebbe un duplicato di `user_permissions`);
aggiunte `permission_catalog`, `ai_messages`, `weekly_staff_plan_targets` (ore richieste e riposi per plan).

## Frontend

`frontend/src/modules/*` un modulo per area; `security/AccessContext` legge `bigi_my_access()` solo per decidere
cosa **mostrare**. Il service worker mette in cache solo la shell dell'app, mai dati aziendali.
