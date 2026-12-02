# Sicurezza

## Modello dei ruoli

- **ADMIN** (`profiles.role = 'admin'`): accesso completo. Unico ruolo che vede finanza, costi, prezzi d'acquisto, ricette, contratti, turni di tutti, audit, AI direzionale.
- **EMPLOYEE**: nessun permesso implicito. Riceve capacità dal catalogo `permission_catalog`, **solo non finanziarie**, per locale e con eventuale scadenza. La revoca è immediata (`revoked_at`).

Un dipendente con un permesso valido "su tutti i locali" lo esercita comunque **solo nei locali assegnati** (`employee_locations`): verificato in `bigi_has_permission` e coperto da test.

## Dove sono applicate le regole

| Livello | Meccanismo |
|---|---|
| Database | RLS su tutte le nuove tabelle; `revoke all … from anon`; RPC `SECURITY DEFINER` con `set search_path = public, pg_temp` e controllo esplicito di permesso e locale |
| Ruoli | trigger `bigi_guard_profile_role` su `profiles`: un utente non può cambiare il proprio ruolo |
| Audit | `audit_logs` append-only (trigger che blocca UPDATE/DELETE anche al proprietario), leggibile solo dalla direzione |
| API / Edge Functions | verifica JWT lato server (`auth.getUser`), lettura del ruolo, client con JWT utente, body limitato, parametri validati, errori controllati, CORS limitato alle origini configurate |
| AI | nessun SQL arbitrario; strumenti fissi; scritture solo come proposte; ri-verifica dei permessi al momento dell'esecuzione; contenuti degli strumenti trattati come dati (anti prompt-injection) |
| Rate limiting | `bigi_ai_begin_request`: limiti per minuto e per giorno configurabili, serializzati con advisory lock |
| Segreti | `OPENAI_API_KEY` solo nei segreti delle Edge Functions; il frontend riceve solo la publishable key |
| Duplicati | chiavi di idempotenza su prenotazioni e proposte; una proposta si esegue una sola volta (lock + stato) |

## Test di sicurezza automatici (`supabase/tests/sql/01_security.sql`)

Dipendente non promuovibile da sé · nessun auto-conferimento di permessi · audit, impostazioni, ricette, contratti invisibili ·
validatore turni e food cost rifiutati · permesso che non "trapela" su un altro locale · anonimi respinti su prenotazioni, clienti e RPC AI ·
audit non modificabile. Le Edge Functions sono testate per 401 (token errato/assente), 403 (dipendente), 400 (input non valido), 429 (rate limit).

## Viste esistenti — azione richiesta

Le viste già presenti (`stock_alerts`, `inventory_dashboard`, `reorder_*`, `*_monthly_*`) sono usate dalla dashboard e dagli strumenti AI.
Una vista PostgreSQL senza `security_invoker = true` gira con i diritti del proprietario e **ignora la RLS** del chiamante.
Dall'inventario (query 11) verificare per ciascuna:

1. viste finanziarie → `alter view … set (security_invoker = true)` **oppure** `revoke select … from authenticated` e accesso solo tramite RPC che verifica `bigi_is_admin()`;
2. viste di magazzino visibili ai dipendenti → non devono contenere prezzi d'acquisto né valori; se li contengono, creare una vista "staff" senza tali colonne.

La PWA nasconde le colonne economiche ai dipendenti, ma è solo una difesa aggiuntiva: la regola vincolante deve stare nel database.

## Privacy clienti (GDPR)

- Minimizzazione: lo storico spesa **non** è salvato nel CRM (deriva da POS/vendite, solo direzione).
- Campi `privacy_basis`, `consent_at`, `retention_until`; ricorrenze salvate solo se comunicate volontariamente.
- `bigi_anonymize_customer()` (solo direzione): rimuove dati identificativi e preferenze mantenendo gli aggregati.
- Le preferenze distinguono `explicit` / `observed` / `ai_suggestion`; i dipendenti non possono inserire `ai_suggestion`.
- Accessi e modifiche ai dati clienti finiscono in `audit_logs`.

## Da completare prima del lancio

- Verifica delle viste esistenti (sopra) e delle policy di Storage per i documenti.
- MFA per gli account della direzione (Supabase Auth → MFA TOTP).
- Durata JWT ridotta (es. 1 ora) e revoca sessioni alla disattivazione di un dipendente.
- Ambienti separati sviluppo / staging / produzione (Supabase branching o progetti distinti).
