# BIGI — Business Intelligence

ERP intelligente proprietario di **BIGI SRL** per *Bistro by Backificio* e *Gigis*.
Supabase/PostgreSQL come backend, PWA React per iPhone/iPad/Mac/Windows/Android, OpenAI tramite Edge Functions.

> Questo repository è **additivo** rispetto al progetto Supabase esistente `bistro-business-control-ai`:
> non ricrea tabelle, funzioni o viste già in produzione (profiles, locations, products, suppliers,
> inventory, stock_movements, daily_sales, expenses, ai_documents, …). Prima di applicare le migrazioni
> seguire **[docs/INVENTARIO.md](docs/INVENTARIO.md)**.

## Contenuto

| Percorso | Cosa contiene |
|---|---|
| `supabase/migrations/` | 6 migrazioni SQL versionate: sicurezza e permessi, audit, AI, CRM clienti, planimetrie, prenotazioni, staff planner, AI Chef, lotti, ordini, motore azioni AI, seed dei 47 tavoli |
| `supabase/functions/bigi-ai-engine-v2/` | V2 del motore vocale (contratto del Comando Rapido iPhone invariato) |
| `supabase/functions/bigi-executive-ai/` | AI direzionale collegata ai dati tramite strumenti autorizzati |
| `supabase/functions/_shared/` | autenticazione, CORS, client OpenAI, validazione |
| `supabase/inventory/schema_inventory.sql` | inventario in sola lettura dello schema esistente |
| `supabase/tests/` | stub dell'ambiente Supabase + test SQL (sicurezza, prenotazioni, turni, azioni AI, food cost) |
| `frontend/` | PWA: dashboard, BIGI AI vocale, prenotazioni, editor planimetrie, staff planner, magazzino, impostazioni, audit |
| `scripts/` | runner dei test database e test di concorrenza |
| `docs/` | architettura, sicurezza, API, distribuzione/backup, stato del progetto |

## Avvio rapido

```bash
# 1. Database (su un PostgreSQL 15+ locale, senza Supabase)
scripts/test-db.sh                      # applica migrazioni su uno stub e lancia i test
KEEP_DB=1 scripts/test-db.sh && scripts/test-db-concurrency.sh

# 2. Edge Functions
cd supabase/functions && deno task check && deno task test

# 3. Frontend
cd frontend && cp .env.example .env.local   # inserire URL e publishable key
npm install && npm run dev                  # http://localhost:5173
npm test && npm run build
```

Distribuzione su Supabase e installazione su iPhone: **[docs/DISTRIBUZIONE.md](docs/DISTRIBUZIONE.md)**.

## Principi (blueprint §31)

- La direzione mantiene il controllo completo; i dipendenti **non** vedono dati finanziari.
- Autorizzazioni verificate **lato server** (RLS + RPC `SECURITY DEFINER` con controlli espliciti), mai solo nell'interfaccia.
- L'AI usa il JWT dell'utente: **ha gli stessi permessi di chi la usa**, non esegue SQL arbitrario,
  e per modificare dati può solo creare **proposte** che l'utente conferma.
- Ogni modifica significativa finisce in `audit_logs` (append-only), con origine `manual` o `ai`.
- Nessuna giacenza negativa, nessun doppio carico, nessuna prenotazione sovrapposta (vincolo `EXCLUDE`).
- Date e orari operativi in `Europe/Rome`; importi in `NUMERIC`.

Documentazione: [Architettura](docs/ARCHITETTURA.md) · [Sicurezza](docs/SICUREZZA.md) · [API](docs/API.md) · [Stato e roadmap](docs/STATO.md)
