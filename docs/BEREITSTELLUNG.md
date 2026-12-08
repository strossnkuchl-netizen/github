# Bereitstellung, Backup und Wiederherstellung

## Umgebungen

Mindestens zwei Supabase-Projekte/Branches verwenden: **Staging** (Test der Migrationen) und **Produktion**. Nie eine Migration in Produktion einspielen, ohne sie vorher auf Staging ausgeführt zu haben.

## 1. Datenbank

```bash
supabase link --project-ref <ref-staging>
supabase db push            # spielt supabase/migrations der Reihe nach ein
# NOTICE des Seeds prüfen: "Bistro by Backificio: 20 Tische angelegt", "Gigis: 27 Tische angelegt"
```

Der *Vorabprüfungs*-Block bricht die Migration ab, wenn das bestehende Schema nicht den Annahmen entspricht (siehe INVENTUR.md): Dann wird nichts verändert.

## 2. Geheimnisse und Edge Functions

```bash
supabase secrets set OPENAI_API_KEY=sk-... OPENAI_MODEL=<geprüftes Modell> \
  BIGI_ALLOWED_ORIGINS=https://<pwa-domain>
supabase functions deploy bigi-ai-engine-v2
supabase functions deploy bigi-executive-ai
```

`OPENAI_MODEL`: Der Referenzcode nutzte `gpt-6-luna`; den genauen, im API-Konto verfügbaren Namen prüfen
(`GET https://api.openai.com/v1/models`) und hier setzen: Eine Codeänderung ist nicht nötig.

Schnelltest:
```bash
curl -s -X POST "$SUPABASE_URL/functions/v1/bigi-ai-engine-v2" \
  -H "Authorization: Bearer $ACCESS_TOKEN" -H "apikey: $PUBLISHABLE_KEY" -H "Content-Type: application/json" \
  -d '{"test": true}'
```

## 3. PWA

```bash
cd frontend && npm ci && npm run build      # Ausgabe in frontend/dist
```
`dist/` auf einem statischen HTTPS-Hosting veröffentlichen (Vercel, Netlify, Cloudflare Pages, Supabase Storage + CDN) mit
SPA-Fallback auf `index.html`. Build-Variablen: `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`.
Die Domain zu `BIGI_ALLOWED_ORIGINS` und zu den *Redirect URLs* von Supabase Auth hinzufügen.

**Installation auf iPhone/iPad:** Safari → BIGI-Domain → Teilen → *Zum Home-Bildschirm*.
Mikrofon und Sprachausgabe funktionieren in Safari (iOS 14.5+); beim ersten Mal fragt iOS nach der Mikrofonfreigabe.
Diktat und Vorlesen verwenden Deutsch (`de-DE`); dafür muss auf dem Gerät eine deutsche Stimme vorhanden sein.

## 4. iPhone-Kurzbefehl

Der Vertrag der V2 ändert sich nicht: Die bestehenden Aktionen (Anmeldung `POST /auth/v1/token?grant_type=password`, dann
`POST /functions/v1/bigi-ai-engine-v2` mit diktierter `question`, Lesen des Feldes `answer`) funktionieren weiter.
Die Antworten kommen jetzt auf Deutsch; im Kurzbefehl ggf. die Sprache der Aktion „Text sprechen“ auf Deutsch stellen.

Um nicht bei jeder Frage E-Mail und Passwort abzufragen:
- empfohlen für den Alltag: die **PWA** (Sitzung mit automatischer Erneuerung, kein gespeichertes Passwort);
- im Kurzbefehl: nur das `refresh_token` (nicht das Passwort) in einer Datei im iCloud-Ordner „Kurzbefehle“ speichern und
  mit `POST /auth/v1/token?grant_type=refresh_token` und Body `{"refresh_token": "..."}` erneuern; das zurückgegebene neue
  `refresh_token` speichern (es ist nur einmal gültig). Bei Verlust des Telefons: Supabase-Dashboard → Authentication → Benutzer → *Sign out*.
- Für Antworten auf Basis der Unternehmensdaten `bigi-executive-ai` mit demselben Body verwenden (`question`, `mode: "voice"`).

## 5. Backup

- **Automatisch**: Supabase erstellt tägliche Backups (Pro-Plan: 7 Tage; PITR für punktgenaue Wiederherstellung aktivieren).
- **Logisch**, wöchentlich, außerhalb von Supabase aufbewahrt (z. B. verschlüsselter Firmenspeicher):
  ```bash
  supabase db dump --linked -f backup/schema_$(date +%F).sql
  supabase db dump --linked --data-only -f backup/data_$(date +%F).sql
  ```
- **Storage** (Dokumente, Bilder): regelmäßige Synchronisierung der privaten Buckets mit einem Skript, das den Service-Key **nur** auf einem Verwaltungsrechner nutzt.

## 6. Wiederherstellung

1. Ein Wiederherstellungsprojekt anlegen (nie direkt die Produktion überschreiben).
2. `psql "$RESTORE_DB_URL" -f backup/schema_<datum>.sql && psql "$RESTORE_DB_URL" -f backup/data_<datum>.sql`
3. `scripts/test-db.sh` gegen eine Kopie und Abfrage 18 der Inventur zur Kontrolle ausführen.
4. Wichtige Zählungen prüfen (47 Tische, künftige Reservierungen, Bestände) und erst dann die PWA auf das wiederhergestellte Projekt umstellen.

Das Audit-Log ist nur anhängend: Eine logische Wiederherstellung löscht die Historie nicht, sie wird zusammen mit den Daten importiert.
Den Wiederherstellungsablauf mindestens einmal vor dem Start erproben.
