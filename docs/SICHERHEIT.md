# Sicherheit

## Rollenmodell

- **ADMIN** (`profiles.role = 'admin'`): voller Zugriff. Einzige Rolle, die Finanzen, Kosten, Einkaufspreise, Rezepte, Verträge, alle Schichten, Audit und die KI der Geschäftsleitung sieht.
- **EMPLOYEE**: keine impliziten Berechtigungen. Erhält Fähigkeiten aus dem Katalog `permission_catalog`, **nur nicht finanzielle**, je Standort und optional befristet. Der Entzug wirkt sofort (`revoked_at`).

Eine Person mit einer gültigen Berechtigung „für alle Standorte“ übt sie trotzdem **nur an den zugeordneten Standorten** aus (`employee_locations`): geprüft in `bigi_has_permission` und durch Tests abgedeckt.

## Wo die Regeln greifen

| Ebene | Mechanismus |
|---|---|
| Datenbank | RLS auf allen neuen Tabellen; `revoke all … from anon`; RPCs mit `SECURITY DEFINER`, `set search_path = public, pg_temp` und expliziter Prüfung von Berechtigung und Standort |
| Rollen | Trigger `bigi_guard_profile_role` auf `profiles`: Niemand kann die eigene Rolle ändern |
| Audit | `audit_logs` nur anhängend (Trigger sperrt UPDATE/DELETE auch für den Eigentümer), nur für die Geschäftsleitung lesbar |
| API / Edge Functions | serverseitige JWT-Prüfung (`auth.getUser`), Lesen der Rolle, Client mit Benutzer-JWT, begrenzter Body, geprüfte Parameter, kontrollierte Fehler, CORS nur für konfigurierte Origins |
| KI | kein beliebiges SQL; feste Tools; Schreiben nur als Vorschlag; erneute Berechtigungsprüfung bei der Ausführung; Tool-Inhalte werden als Daten behandelt (Schutz vor Prompt-Injection) |
| Ratenbegrenzung | `bigi_ai_begin_request`: konfigurierbare Limits pro Minute und Tag, serialisiert per Advisory Lock |
| Geheimnisse | `OPENAI_API_KEY` nur in den Geheimnissen der Edge Functions; das Frontend erhält nur den Publishable Key |
| Duplikate | Idempotenzschlüssel für Reservierungen und Vorschläge; ein Vorschlag wird nur einmal ausgeführt (Sperre + Status) |

## Automatische Sicherheitstests (`supabase/tests/sql/01_security.sql`)

Mitarbeitende können sich nicht selbst befördern · keine Selbstvergabe von Berechtigungen · Audit, Einstellungen, Rezepte, Verträge unsichtbar ·
Schichtprüfung und Food Cost abgelehnt · Berechtigung „sickert“ nicht auf einen anderen Standort durch · Anonyme werden bei Reservierungen, Gästen und KI-RPCs abgewiesen ·
Audit nicht veränderbar. Die Edge Functions sind auf 401 (falsches/fehlendes Token), 403 (Mitarbeitende), 400 (ungültige Eingabe) und 429 (Ratenlimit) getestet.

## Bestehende Views — Handlungsbedarf

Die bereits vorhandenen Views (`stock_alerts`, `inventory_dashboard`, `reorder_*`, `*_monthly_*`) werden vom Dashboard und den KI-Tools genutzt.
Eine PostgreSQL-View ohne `security_invoker = true` läuft mit den Rechten des Eigentümers und **ignoriert die RLS** des Aufrufers.
Anhand der Inventur (Abfrage 11) für jede prüfen:

1. Finanz-Views → `alter view … set (security_invoker = true)` **oder** `revoke select … from authenticated` und Zugriff nur über eine RPC, die `bigi_is_admin()` prüft;
2. für Mitarbeitende sichtbare Lager-Views → dürfen weder Einkaufspreise noch Werte enthalten; falls doch, eine „Personal“-View ohne diese Spalten anlegen.

Die PWA blendet wirtschaftliche Spalten für Mitarbeitende aus, das ist aber nur eine zusätzliche Absicherung: Die verbindliche Regel muss in der Datenbank liegen.

## Datenschutz der Gäste (DSGVO)

- Datenminimierung: Die Ausgabenhistorie wird **nicht** im CRM gespeichert (stammt aus Kasse/Verkauf, nur für die Geschäftsleitung).
- Felder `privacy_basis`, `consent_at`, `retention_until`; Jahrestage werden nur gespeichert, wenn freiwillig mitgeteilt.
- `bigi_anonymize_customer()` (nur Geschäftsleitung): entfernt identifizierende Daten und Vorlieben, behält Aggregate.
- Vorlieben unterscheiden `explicit` / `observed` / `ai_suggestion`; Mitarbeitende können kein `ai_suggestion` eintragen.
- Zugriffe auf und Änderungen an Gästedaten landen in `audit_logs`.

## Vor dem Start zu erledigen

- Prüfung der bestehenden Views (oben) und der Storage-Policies für Dokumente.
- MFA für die Konten der Geschäftsleitung (Supabase Auth → MFA TOTP).
- Kürzere JWT-Laufzeit (z. B. 1 Stunde) und Sitzungsentzug beim Deaktivieren von Mitarbeitenden.
- Getrennte Umgebungen Entwicklung / Staging / Produktion (Supabase Branching oder getrennte Projekte).
