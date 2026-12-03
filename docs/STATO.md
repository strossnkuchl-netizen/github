# Stato del progetto e prossimi passi

Aggiornato al 2 dicembre 2026. Legenda: ✅ consegnato e testato in questo repository · 🟡 parziale · ⏳ da fare · 🏭 già esistente nel progetto Supabase (non in questo repository).

| Fase (blueprint §29) | Stato | Note |
|---|---|---|
| 1 Fondamenta | 🏭 + ✅ | profili/locali/prodotti/fornitori esistenti; aggiunti permessi granulari, assegnazione locali, guardia sul ruolo, audit, impostazioni |
| 2 Magazzino | 🏭 + 🟡 | movimenti esistenti; aggiunti lotti e scadenze; collegamento PWA/AI a `move_stock` dopo l'inventario delle firme |
| 3 Controllo economico | 🏭 | viste economiche esistenti esposte in dashboard e AI (sola lettura, con fonte) |
| 4 Documenti intelligenti | 🏭 | infrastruttura documentale esistente; nessuna modifica |
| 5 Acquisti e POS | 🏭 + 🟡 | aggiunti ordini fornitore (struttura); riconciliazione fattura/DDT esistente da completare |
| 6 Motore AI | ✅ | Executive AI con strumenti autorizzati, motore proposte → conferma → esecuzione → audit, rate limit, log costi |
| 7 Assistente vocale | ✅ | V2 con contratto Shortcut invariato e test di contratto; dettatura e sintesi vocale nella PWA |
| 8 AI fotografica | ⏳ | prossima: `bigi-vision` (upload in bucket privato, hash, duplicati, estrazione strutturata, conferma) |
| 9 AI Chef | 🟡 | ricette, food cost su prezzo netto, menu, allergeni con verifica umana obbligatoria; manca la generazione AI di ricette/immagini |
| 10 Guest | ✅ | CRM con preferenze explicit/observed/AI, tavoli preferiti per condizione (es. pioggia), VIP, visite, anonimizzazione |
| 11 Prenotazioni e planimetrie | ✅ | 47 tavoli, disponibilità, unione tavoli, nessuna sovrapposizione (testato in concorrenza), editor touch, versioni stagionali |
| 12 Staff Planner | ✅ | turni notturni e spezzati, pause, monte ore, validatore deterministico, approvazione/pubblicazione, versioni, vista dipendente; manca export PDF |
| 13 Interfaccia | 🟡 | PWA installabile, tema chiaro/scuro, dashboard, moduli principali; mancano loghi originali e notifiche |
| 14 Collaudo | 🟡 | test automatici DB/Edge/frontend + CI; mancano test end-to-end su staging e collaudo backup |
| 15 Integrazioni | ⏳ | KEEPUP Smart dopo il lancio |

## Prossimi passi consigliati (in ordine)

1. **Inventario** (docs/INVENTARIO.md) e applicazione su staging; risolvere le voci 6–9 della checklist.
2. **Viste esistenti**: `security_invoker` / viste staff senza prezzi (SICUREZZA.md).
3. **Magazzino AI**: ramo `stock_movement` in `bigi_execute_action` usando `move_stock`; Edge Function `bigi-staff-ai` per i dipendenti (solo magazzino, locali assegnati).
4. **BIGI Vision**: Edge Function per foto prodotti e documenti, riusando `ai_documents` e i flussi di approvazione già esistenti.
5. **Notifiche** (§25): tabella `notifications` + trigger su scorte, scadenze, documenti, VIP, plan; push Web per la PWA.
6. **Export PDF** di plan e menu; **loghi originali** dei locali in `frontend/public`.
7. Collaudo generale su staging, test di ripristino backup, lancio privato.
