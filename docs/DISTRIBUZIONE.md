# Distribuzione, backup e ripristino

## Ambienti

Usare almeno due progetti/branch Supabase: **staging** (test delle migrazioni) e **produzione**. Mai applicare una migrazione in produzione senza averla eseguita su staging.

## 1. Database

```bash
supabase link --project-ref <ref-staging>
supabase db push            # applica supabase/migrations nell'ordine
# verificare i NOTICE del seed: "Bistro by Backificio: 20 tavoli creati", "Gigis: 27 tavoli creati"
```

Il blocco *preflight* annulla la migrazione se lo schema esistente non corrisponde alle ipotesi (vedi INVENTARIO.md): in quel caso nulla viene modificato.

## 2. Segreti ed Edge Functions

```bash
supabase secrets set OPENAI_API_KEY=sk-... OPENAI_MODEL=<modello verificato> \
  BIGI_ALLOWED_ORIGINS=https://<dominio-pwa>
supabase functions deploy bigi-ai-engine-v2
supabase functions deploy bigi-executive-ai
```

`OPENAI_MODEL`: il codice di riferimento usava `gpt-6-luna`; verificare il nome esatto disponibile sull'account API
(`GET https://api.openai.com/v1/models`) e impostarlo qui: nessuna modifica al codice è necessaria.

Test rapido:
```bash
curl -s -X POST "$SUPABASE_URL/functions/v1/bigi-ai-engine-v2" \
  -H "Authorization: Bearer $ACCESS_TOKEN" -H "apikey: $PUBLISHABLE_KEY" -H "Content-Type: application/json" \
  -d '{"test": true}'
```

## 3. PWA

```bash
cd frontend && npm ci && npm run build      # output in frontend/dist
```
Pubblicare `dist/` su un hosting statico HTTPS (Vercel, Netlify, Cloudflare Pages, Supabase Storage + CDN) con
fallback SPA su `index.html`. Variabili di build: `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`.
Aggiungere il dominio a `BIGI_ALLOWED_ORIGINS` e agli *Redirect URLs* di Supabase Auth.

**Installazione su iPhone/iPad:** Safari → dominio BIGI → Condividi → *Aggiungi alla schermata Home*.
Microfono e sintesi vocale funzionano in Safari (iOS 14.5+); al primo uso iOS chiede il permesso del microfono.

## 4. Comando Rapido iPhone

Il contratto della V2 non cambia: le azioni esistenti (login `POST /auth/v1/token?grant_type=password`, poi
`POST /functions/v1/bigi-ai-engine-v2` con `question` dettata, lettura del campo `answer`) continuano a funzionare.

Per non chiedere email e password a ogni domanda:
- uso quotidiano consigliato: la **PWA** (sessione con refresh automatico, nessuna password memorizzata);
- nel Comando Rapido: salvare solo il `refresh_token` (non la password) in un file nella cartella Comandi di iCloud e
  rinnovare con `POST /auth/v1/token?grant_type=refresh_token` body `{"refresh_token": "..."}`; salvare il nuovo
  `refresh_token` restituito (è monouso). In caso di smarrimento del telefono: Dashboard Supabase → Authentication → utente → *Sign out*.
- Per risposte basate sui dati aziendali usare `bigi-executive-ai` con lo stesso body (`question`, `mode: "voice"`).

## 5. Backup

- **Automatici**: Supabase esegue backup giornalieri (piano Pro: 7 giorni; abilitare PITR per il ripristino puntuale).
- **Logici** settimanali, conservati fuori da Supabase (es. storage cifrato aziendale):
  ```bash
  supabase db dump --linked -f backup/schema_$(date +%F).sql
  supabase db dump --linked --data-only -f backup/data_$(date +%F).sql
  ```
- **Storage** (documenti, immagini): sincronizzazione periodica dei bucket privati con uno script che usa la service key **solo** su una macchina amministrativa.

## 6. Ripristino

1. Creare un progetto di ripristino (mai sovrascrivere direttamente la produzione).
2. `psql "$RESTORE_DB_URL" -f backup/schema_<data>.sql && psql "$RESTORE_DB_URL" -f backup/data_<data>.sql`
3. Eseguire `scripts/test-db.sh` contro una copia e la query 18 dell'inventario per controllo.
4. Verificare i conteggi chiave (tavoli 47, prenotazioni future, giacenze) e solo allora puntare la PWA al progetto ripristinato.

L'audit è append-only: un ripristino logico non cancella la storia, la si importa insieme ai dati.
Collaudare la procedura di ripristino almeno una volta prima del lancio.
