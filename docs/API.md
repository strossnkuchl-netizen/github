# API

Tutte le chiamate richiedono `Authorization: Bearer <access_token>` e `apikey: <publishable key>`.

## Edge Functions

### `POST /functions/v1/bigi-ai-engine-v2` (direzione)

Contratto del Comando Rapido iPhone, invariato rispetto alla V2 di riferimento.

| Campo body | Tipo | Note |
|---|---|---|
| `question` | string ≤ 4000 | obbligatorio salvo `test: true` |
| `test` | boolean | `true` senza domanda → test di connessione |
| `mode` | `"voice"` (predefinito) \| `"text"` | in voce: risposta breve senza markdown |

Risposta 200: `{ success, engine, mode, model, answer, usage }` — `mode` ∈ `executive_test`, `executive_voice`, `executive_text`.
Errori: 400 richiesta non valida/domanda mancante/troppo lunga · 401 sessione non valida · 403 non direzione · 405 metodo · 429 rate limit · 500 configurazione · 502 errore OpenAI · 504 timeout.

### `POST /functions/v1/bigi-executive-ai` (direzione)

Body: `{ question, mode?, conversation_id? }` → `{ success, answer, conversation_id, proposals[], tools_used[], model, usage }`.

Strumenti disponibili per il modello (tutti con il JWT dell'utente):

| Strumento | Tipo | Fonte |
|---|---|---|
| get_low_stock, get_inventory, get_inventory_by_category, get_reorder_items, get_reorder_blocked, prepare_supplier_order | lettura | viste di magazzino esistenti |
| get_sales_summary, get_expense_summary, get_profitability, get_income_statement, get_company_income_statement, get_cost_structure | lettura | viste economiche esistenti |
| get_expiring_batches | lettura | `bigi_expiring_batches` |
| find_customer, check_table_availability, get_reservations, get_staff_overview, validate_staff_plan | lettura | tabelle/RPC BIGI |
| propose_reservation, propose_customer_table_preference, propose_customer_preference, propose_staff_plan | **proposta** | `bigi_propose_action` |

Le proposte si confermano dall'app con `rpc('bigi_decide_action', { p_proposal_id, p_decision: 'approved' | 'rejected' })`.

## RPC (PostgREST `POST /rest/v1/rpc/<nome>`)

| RPC | Chi | Descrizione |
|---|---|---|
| `bigi_my_access()` | tutti | ruolo, locali, permessi dell'utente |
| `bigi_find_available_tables(p_location, p_starts_at, p_ends_at, p_party_size)` | reservations.manage | tavoli liberi della configurazione attiva |
| `bigi_create_reservation(p_location, p_starts_at, p_party_size, p_table_ids, p_guest_name, …, p_idempotency_key)` | reservations.manage | transazionale, verifica capienza e sovrapposizioni |
| `bigi_cancel_reservation(p_reservation_id, p_reason)` | reservations.manage | libera i tavoli |
| `bigi_floor_status(p_location, p_at)` | reservations.manage / floor_plan.edit | stato per tavolo: free/occupied/reserved/vip/unavailable |
| `bigi_activate_floor_plan(p_version_id)` · `bigi_clone_floor_plan(p_version_id, p_name, p_season)` | floor_plan.edit | configurazioni stagionali e ripristino |
| `bigi_seed_floor_plan(p_location, 'bistro' \| 'gigis')` | direzione | crea la planimetria iniziale |
| `bigi_anonymize_customer(p_customer_id)` | direzione | GDPR |
| `bigi_validate_staff_plan(p_plan_id)` | direzione | elenco `{severity, code, employee_id, work_date, message}` |
| `bigi_set_staff_plan_status_rpc(p_plan_id, p_status)` | direzione | approvazione bloccata se ci sono errori |
| `bigi_clone_staff_plan(p_plan_id)` | direzione | nuova versione modificabile |
| `bigi_my_shifts(p_from, p_to)` | shifts.view_own | solo turni propri di plan pubblicati |
| `bigi_recipe_cost(p_recipe_id)` | direzione | costo porzione, prezzo netto, food cost % |
| `bigi_verify_allergens(p_menu_item_id)` · `bigi_publish_menu(p_menu_version_id)` | direzione | pubblicazione solo con allergeni verificati |
| `bigi_propose_action(…)` · `bigi_decide_action(p_proposal_id, p_decision, p_note)` | secondo l'azione | motore azioni AI |
| `bigi_ai_begin_request(p_function)` · `bigi_ai_end_request(…)` | autenticati | rate limit e costi AI (usate dalle Edge Functions) |

Codici di errore significativi: `42501` permesso negato · `23P01` sovrapposizione · `23514` vincolo di business · `22023` parametro non valido · `P0002` non trovato.
