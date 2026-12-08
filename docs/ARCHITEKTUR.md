# Architektur

```
iPhone (Kurzbefehl) ─────┐
PWA (React/Vite)  ───────┼──► Supabase Auth (JWT) ──► Edge Functions ──► OpenAI Responses API
                         │                                │  (Benutzer-JWT)
                         └──► PostgREST / RPC ────────────┴──► PostgreSQL (RLS, RPCs, Trigger, Audit)
```

Logischer Ablauf (Blueprint §2.3): Benutzer → App → Authentifizierung → Berechtigungsprüfung → Edge Function → Datenbank/KI → Validierung → Antwort.

## Wichtige Entscheidungen

| Thema | Entscheidung | Grund |
|---|---|---|
| Datenzugriff aus Edge Functions | Supabase-Client mit dem **JWT des Benutzers**, nie mit dem Service-Key | RLS gilt auch für die KI (§31.18) |
| Komplexe Schreibvorgänge | RPCs mit `SECURITY DEFINER`, festem `search_path` und expliziten Prüfungen (`bigi_has_permission`) | Transaktionssicherheit und Regeln an einer Stelle |
| Einfache Schreibvorgänge (CRUD der Geschäftsleitung) | Tabellen mit RLS | weniger Code, gleiche Sicherheit |
| Berechtigungen | `permission_catalog` (nur **nicht finanzielle** Fähigkeiten) + `user_permissions` je Standort, mit Ablauf und Entzug | §4.1 feingranulare Berechtigungen, §4.3 |
| Standorte | `employee_profiles` + `employee_locations`; alle Policies filtern nach `location_id` | getrennte und gemeinsame Verwaltung (§31.13) |
| Audit | generischer Trigger `bigi_audit_trigger` → `audit_logs` (nur anhängend); Herkunft `ai` wird vom Aktionsmodul gesetzt | §23 |
| KI, die Daten ändert | `bigi_propose_action` → menschliche Bestätigung → `bigi_decide_action` (Zeilensperre, genau einmalige Ausführung, Rollback bei Fehler) | §6.3 Schritte 9–12 |
| Reservierungen | `reservation_tables.period tstzrange` + `EXCLUDE USING gist` | keine Überschneidungen, auch bei gleichzeitigen Anfragen (mit 12 parallelen Sitzungen getestet) |
| Tischpläne | Identität des Tisches (`restaurant_tables`) getrennt von der Position (`floor_plan_elements` je Version) | saisonale Konfigurationen und Wiederherstellung ohne Verlust der Historie |
| Schichten | `timestamptz` + lokaler `work_date`; deterministische SQL-Prüfung; Freigabe gesperrt, solange Fehler bestehen | Nacht- und geteilte Dienste; die KI ist nicht die einzige Kontrolle (§21.4) |
| Zeitzone | alles als `timestamptz`, Darstellung und Tagesberechnungen in `Europe/Rome` | §5.3 |
| Sprache | Oberfläche, Fehlermeldungen, KI-Anweisungen und Dokumentation auf Deutsch; Bezeichner und Statuscodes Englisch | stabile Schnittstellen, deutschsprachige Bedienung |

## Module und Tabellen

| Modul | Tabellen | Wichtige RPCs |
|---|---|---|
| Sicherheit | permission_catalog, user_permissions, employee_profiles, employee_locations, company_settings, audit_logs | bigi_is_admin, bigi_has_location, bigi_has_permission, bigi_my_access |
| KI | ai_conversations, ai_messages, ai_action_proposals, ai_action_approvals, ai_usage_logs | bigi_ai_begin_request / end_request (Ratenlimit), bigi_propose_action, bigi_decide_action |
| Tischpläne | restaurant_areas, restaurant_tables, floor_plan_versions, floor_plan_elements | bigi_floor_status, bigi_activate_floor_plan, bigi_clone_floor_plan, bigi_seed_floor_plan |
| Gäste | customers, customer_preferences, customer_table_preferences, customer_vip_status, customer_visits | bigi_anonymize_customer |
| Reservierungen | reservations, reservation_tables, reservation_events | bigi_find_available_tables, bigi_create_reservation, bigi_cancel_reservation |
| Personal | employee_contracts, employee_availability, employee_absences, weekly_staff_plans, weekly_staff_plan_targets, employee_shifts, employee_shift_breaks | bigi_validate_staff_plan, bigi_set_staff_plan_status_rpc, bigi_clone_staff_plan, bigi_my_shifts |
| KI-Koch / Einkauf | recipes, recipe_ingredients, recipe_images, menu_versions, menu_items, menu_item_allergens, product_batches, purchase_orders, purchase_order_lines | bigi_recipe_cost, bigi_verify_allergens, bigi_publish_menu; View bigi_expiring_batches |

Namen gegenüber Blueprint §5.2: `employee_permissions` wurde **nicht** angelegt (wäre ein Duplikat von `user_permissions`);
ergänzt wurden `permission_catalog`, `ai_messages`, `weekly_staff_plan_targets` (Sollstunden und Ruhetage je Plan).

Gespeicherte Werte auf Deutsch: Abwesenheitsarten (`urlaub`, `krankheit`, `freistellung`, `ruhetag`, `schulung`, `sonstiges`)
und die 14 Allergene nach Verordnung (EU) 1169/2011 (`gluten`, `krebstiere`, `eier`, `fisch`, `erdnuesse`, `soja`, `milch`,
`schalenfruechte`, `sellerie`, `senf`, `sesam`, `sulfite`, `lupinen`, `weichtiere`).

## Frontend

`frontend/src/modules/*` ein Modul je Bereich; `security/AccessContext` liest `bigi_my_access()` nur, um zu entscheiden,
was **angezeigt** wird. Routen: `/`, `/ai`, `/reservierungen`, `/tischplaene`, `/personal`, `/lager`, `/einstellungen`, `/audit`.
Datum, Zahlen und Sprachein-/-ausgabe nutzen `de-DE`. Der Service Worker speichert nur die App-Hülle zwischen, nie Unternehmensdaten.
