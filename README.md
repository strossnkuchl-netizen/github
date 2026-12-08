# BIGI — Business Intelligence

Eigenes intelligentes ERP der **BIGI SRL** für *Bistro by Backificio* und *Gigis*.
Supabase/PostgreSQL als Backend, React-PWA für iPhone/iPad/Mac/Windows/Android, OpenAI über Edge Functions.

> Dieses Repository ist **additiv** gegenüber dem bestehenden Supabase-Projekt `bistro-business-control-ai`:
> Es legt keine Tabellen, Funktionen oder Views neu an, die bereits produktiv sind (profiles, locations, products, suppliers,
> inventory, stock_movements, daily_sales, expenses, ai_documents, …). Vor dem Einspielen der Migrationen
> **[docs/INVENTUR.md](docs/INVENTUR.md)** befolgen.

## Inhalt

| Pfad | Inhalt |
|---|---|
| `supabase/migrations/` | 6 versionierte SQL-Migrationen: Sicherheit und Berechtigungen, Audit, KI, Gäste-CRM, Tischpläne, Reservierungen, Schichtplaner, KI-Koch, Chargen, Bestellungen, KI-Aktionsmodul, Seed der 47 Tische |
| `supabase/functions/bigi-ai-engine-v2/` | V2 der Sprach-Engine (Vertrag des iPhone-Kurzbefehls unverändert) |
| `supabase/functions/bigi-executive-ai/` | KI der Geschäftsleitung, über autorisierte Tools mit den Daten verbunden |
| `supabase/functions/_shared/` | Authentifizierung, CORS, OpenAI-Client, Validierung |
| `supabase/inventory/schema_inventory.sql` | rein lesende Inventur des bestehenden Schemas |
| `supabase/tests/` | Stub der Supabase-Umgebung + SQL-Tests (Sicherheit, Reservierungen, Schichten, KI-Aktionen, Food Cost) |
| `frontend/` | PWA: Dashboard, BIGI AI mit Sprache, Reservierungen, Tischplan-Editor, Schichtplaner, Lager, Einstellungen, Audit |
| `scripts/` | Testlauf für die Datenbank und Nebenläufigkeitstest |
| `docs/` | Architektur, Sicherheit, API, Bereitstellung/Backup, Projektstatus |

## Schnellstart

```bash
# 1. Datenbank (auf einem lokalen PostgreSQL 15+, ohne Supabase)
scripts/test-db.sh                      # spielt die Migrationen in einen Stub ein und startet die Tests
KEEP_DB=1 scripts/test-db.sh && scripts/test-db-concurrency.sh

# 2. Edge Functions
cd supabase/functions && deno task check && deno task test

# 3. Frontend
cd frontend && cp .env.example .env.local   # URL und Publishable Key eintragen
npm install && npm run dev                  # http://localhost:5173
npm test && npm run build
```

Bereitstellung auf Supabase und Installation auf dem iPhone: **[docs/BEREITSTELLUNG.md](docs/BEREITSTELLUNG.md)**.

## Grundsätze (Blueprint §31)

- Die Geschäftsleitung behält die volle Kontrolle; Mitarbeitende sehen **keine** Finanzdaten.
- Berechtigungen werden **serverseitig** geprüft (RLS + RPCs mit `SECURITY DEFINER` und expliziten Prüfungen), nie nur in der Oberfläche.
- Die KI nutzt das JWT des Benutzers: **Sie hat dieselben Rechte wie die Person, die sie verwendet**, führt kein beliebiges SQL aus
  und kann Daten nur über **Vorschläge** ändern, die der Benutzer bestätigt.
- Jede wesentliche Änderung landet in `audit_logs` (nur anhängend), mit Herkunft `manual` oder `ai`.
- Keine negativen Bestände, keine doppelten Wareneingänge, keine überlappenden Reservierungen (Constraint `EXCLUDE`).
- Betriebliche Datums- und Zeitangaben in `Europe/Rome`; Beträge als `NUMERIC`.
- Oberfläche, Meldungen und KI-Antworten sind auf Deutsch; technische Bezeichner (Tabellen, Funktionen, Statuscodes) bleiben Englisch.

Dokumentation: [Architektur](docs/ARCHITEKTUR.md) · [Sicherheit](docs/SICHERHEIT.md) · [API](docs/API.md) · [Status und Fahrplan](docs/STATUS.md)
