# API

Alle Aufrufe erfordern `Authorization: Bearer <access_token>` und `apikey: <publishable key>`.
Fehlermeldungen (`error`) und KI-Antworten (`answer`) sind auf Deutsch; Feldnamen und Statuscodes bleiben Englisch.

## Edge Functions

### `POST /functions/v1/bigi-ai-engine-v2` (Geschäftsleitung)

Vertrag des iPhone-Kurzbefehls, unverändert gegenüber der Referenz-V2.

| Body-Feld | Typ | Hinweis |
|---|---|---|
| `question` | string ≤ 4000 | Pflicht, außer bei `test: true` |
| `test` | boolean | `true` ohne Frage → Verbindungstest |
| `mode` | `"voice"` (Standard) \| `"text"` | bei Sprache: kurze Antwort ohne Markdown |

Antwort 200: `{ success, engine, mode, model, answer, usage }` — `mode` ∈ `executive_test`, `executive_voice`, `executive_text`.
Fehler: 400 ungültige Anfrage/Frage fehlt/zu lang · 401 ungültige Sitzung · 403 nicht Geschäftsleitung · 405 Methode · 429 Ratenlimit · 500 Konfiguration · 502 OpenAI-Fehler · 504 Zeitüberschreitung.

### `POST /functions/v1/bigi-executive-ai` (Geschäftsleitung)

Body: `{ question, mode?, conversation_id? }` → `{ success, answer, conversation_id, proposals[], tools_used[], model, usage }`.

Für das Modell verfügbare Tools (alle mit dem JWT des Benutzers):

| Tool | Art | Quelle |
|---|---|---|
| get_low_stock, get_inventory, get_inventory_by_category, get_reorder_items, get_reorder_blocked, prepare_supplier_order | lesend | bestehende Lager-Views |
| get_sales_summary, get_expense_summary, get_profitability, get_income_statement, get_company_income_statement, get_cost_structure | lesend | bestehende Finanz-Views |
| get_expiring_batches | lesend | `bigi_expiring_batches` |
| find_customer, check_table_availability, get_reservations, get_staff_overview, validate_staff_plan | lesend | BIGI-Tabellen/RPCs |
| propose_reservation, propose_customer_table_preference, propose_customer_preference, propose_staff_plan | **Vorschlag** | `bigi_propose_action` (Status `wartet_auf_bestaetigung`) |

Vorschläge werden in der App bestätigt mit `rpc('bigi_decide_action', { p_proposal_id, p_decision: 'approved' | 'rejected' })`.

## RPCs (PostgREST `POST /rest/v1/rpc/<name>`)

| RPC | Wer | Beschreibung |
|---|---|---|
| `bigi_my_access()` | alle | Rolle, Standorte, Berechtigungen des Benutzers |
| `bigi_find_available_tables(p_location, p_starts_at, p_ends_at, p_party_size)` | reservations.manage | freie Tische der aktiven Konfiguration |
| `bigi_create_reservation(p_location, p_starts_at, p_party_size, p_table_ids, p_guest_name, …, p_idempotency_key)` | reservations.manage | transaktional, prüft Platzzahl und Überschneidungen |
| `bigi_cancel_reservation(p_reservation_id, p_reason)` | reservations.manage | gibt die Tische frei |
| `bigi_floor_status(p_location, p_at)` | reservations.manage / floor_plan.edit | Status je Tisch: free/occupied/reserved/vip/unavailable |
| `bigi_activate_floor_plan(p_version_id)` · `bigi_clone_floor_plan(p_version_id, p_name, p_season)` | floor_plan.edit | saisonale Konfigurationen und Wiederherstellung |
| `bigi_seed_floor_plan(p_location, 'bistro' \| 'gigis')` | Geschäftsleitung | legt den ersten Tischplan an |
| `bigi_anonymize_customer(p_customer_id)` | Geschäftsleitung | DSGVO |
| `bigi_validate_staff_plan(p_plan_id)` | Geschäftsleitung | Liste `{severity, code, employee_id, work_date, message}` |
| `bigi_set_staff_plan_status_rpc(p_plan_id, p_status)` | Geschäftsleitung | Freigabe gesperrt, solange Fehler bestehen |
| `bigi_clone_staff_plan(p_plan_id)` | Geschäftsleitung | neue bearbeitbare Version |
| `bigi_my_shifts(p_from, p_to)` | shifts.view_own | nur eigene Schichten veröffentlichter Pläne |
| `bigi_recipe_cost(p_recipe_id)` | Geschäftsleitung | Kosten je Portion, Nettopreis, Food Cost % |
| `bigi_verify_allergens(p_menu_item_id)` · `bigi_publish_menu(p_menu_version_id)` | Geschäftsleitung | Veröffentlichung nur mit geprüften Allergenen |
| `bigi_propose_action(…)` · `bigi_decide_action(p_proposal_id, p_decision, p_note)` | je nach Aktion | KI-Aktionsmodul |
| `bigi_ai_begin_request(p_function)` · `bigi_ai_end_request(…)` | angemeldete Benutzer | Ratenlimit und KI-Kosten (von den Edge Functions genutzt) |

Wichtige Fehlercodes: `42501` Zugriff verweigert · `23P01` Überschneidung · `23514` Geschäftsregel · `22023` ungültiger Parameter · `P0002` nicht gefunden.
