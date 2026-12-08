# Projektstatus und nächste Schritte

Stand: 8. Dezember 2026. Legende: ✅ in diesem Repository geliefert und getestet · 🟡 teilweise · ⏳ offen · 🏭 bereits im Supabase-Projekt vorhanden (nicht in diesem Repository).

| Phase (Blueprint §29) | Status | Hinweise |
|---|---|---|
| 1 Grundlagen | 🏭 + ✅ | Profile/Standorte/Produkte/Lieferanten vorhanden; ergänzt: feingranulare Berechtigungen, Standortzuordnung, Rollenschutz, Audit, Einstellungen |
| 2 Lager | 🏭 + 🟡 | Bewegungen vorhanden; ergänzt: Chargen und Ablaufdaten; Anbindung PWA/KI an `move_stock` nach Erfassung der Signaturen |
| 3 Wirtschaftliche Kontrolle | 🏭 | bestehende Finanz-Views in Dashboard und KI eingebunden (nur lesend, mit Quelle) |
| 4 Intelligente Dokumente | 🏭 | bestehende Dokumenten-Infrastruktur; keine Änderung |
| 5 Einkauf und Kasse | 🏭 + 🟡 | Lieferantenbestellungen ergänzt (Struktur); Abgleich Rechnung/Lieferschein noch offen |
| 6 KI-Engine | ✅ | Executive AI mit autorisierten Tools, Ablauf Vorschlag → Bestätigung → Ausführung → Audit, Ratenlimit, Kostenprotokoll |
| 7 Sprachassistent | ✅ | V2 mit unverändertem Kurzbefehl-Vertrag und Vertragstest; Diktat und Sprachausgabe in der PWA (Deutsch) |
| 8 Foto-KI | ⏳ | als Nächstes: `bigi-vision` (Upload in privaten Bucket, Hash, Duplikate, strukturierte Erfassung, Bestätigung) |
| 9 KI-Koch | 🟡 | Rezepte, Food Cost auf Nettopreis, Speisekarten, Allergene mit verpflichtender menschlicher Prüfung; KI-Erzeugung von Rezepten/Bildern fehlt noch |
| 10 Gäste | ✅ | CRM mit Vorlieben explicit/observed/KI, Lieblingstische je Bedingung (z. B. Regen), VIP, Besuche, Anonymisierung |
| 11 Reservierungen und Tischpläne | ✅ | 47 Tische, Verfügbarkeit, Tische zusammenstellen, keine Überschneidungen (nebenläufig getestet), Touch-Editor, saisonale Versionen |
| 12 Schichtplaner | ✅ | Nacht- und geteilte Dienste, Pausen, Stundenkonto, deterministische Prüfung, Freigabe/Veröffentlichung, Versionen, Mitarbeiteransicht; PDF-Export fehlt |
| 13 Oberfläche | 🟡 | installierbare PWA auf Deutsch, helles/dunkles Design, Dashboard, Hauptmodule; Original-Logos und Benachrichtigungen fehlen |
| 14 Abnahme | 🟡 | automatische Tests DB/Edge/Frontend + CI; End-to-End-Tests auf Staging und Backup-Probe fehlen |
| 15 Integrationen | ⏳ | KEEPUP Smart nach dem Start |

## Sprache

Die gesamte Anwendung ist auf Deutsch übersetzt: Oberfläche und Routen, Datenbankmeldungen, KI-Anweisungen (BIGI antwortet auf Deutsch),
Tool-Beschreibungen, Seed-Daten der Tischpläne, Kommentare, Tests und Dokumentation. Technische Bezeichner und Statuscodes bleiben Englisch.

## Empfohlene nächste Schritte (in dieser Reihenfolge)

1. **Inventur** (docs/INVENTUR.md) und Einspielen auf Staging; Punkte 6–9 der Checkliste klären.
2. **Bestehende Views**: `security_invoker` / Personal-Views ohne Preise (SICHERHEIT.md).
3. **Lager-KI**: Zweig `stock_movement` in `bigi_execute_action` mit `move_stock`; Edge Function `bigi-staff-ai` für Mitarbeitende (nur Lager, zugeordnete Standorte).
4. **BIGI Vision**: Edge Function für Produkt- und Dokumentfotos, unter Wiederverwendung von `ai_documents` und der bestehenden Freigabeabläufe.
5. **Benachrichtigungen** (§25): Tabelle `notifications` + Trigger für Bestände, Ablaufdaten, Dokumente, VIP, Pläne; Web-Push für die PWA.
6. **PDF-Export** von Plänen und Speisekarten; **Original-Logos** der Standorte in `frontend/public`.
7. Gesamtabnahme auf Staging, Backup-Wiederherstellungstest, privater Start.
