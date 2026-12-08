# Inventur des bestehenden Schemas (vor jedem Eingriff)

Der Blueprint (§32) verlangt, Tabellen, Funktionen, RLS-Policies, Edge Functions und Migrationen
**vor** jeder Änderung am Projekt zu erfassen. Dieses Repository enthält das produktive Schema noch nicht:
Die BIGI-Migrationen wurden so geschrieben, dass sie additiv daran andocken.

## Ablauf

1. **Backup** des Projekts (Dashboard → Database → Backups oder `supabase db dump`; siehe BEREITSTELLUNG.md).
2. `supabase/inventory/schema_inventory.sql` im SQL-Editor ausführen (nur lesend).
3. Das entfernte Schema als Ausgangsbasis versionieren:
   ```bash
   supabase link --project-ref <project-ref>
   supabase db pull            # erzeugt supabase/migrations/<timestamp>_remote_schema.sql
   ```
   Die Datei mit einem Zeitstempel **vor** `20261202090000` umbenennen, damit die Ausgangsbasis vor den BIGI-Migrationen läuft.
4. Die Checkliste unten prüfen und die Antworten in `docs/inventory/<datum>.md` festhalten.
5. Die Migrationen zuerst auf einem **Entwicklungs-Branch/-Projekt** einspielen (`supabase db push` auf Staging), dann in Produktion.

## Checkliste der Annahmen

Die Migrationen brechen von selbst ab (*Vorabprüfungs*-Block), wenn die ersten beiden nicht zutreffen.

| # | Annahme | Verwendet in | Falls abweichend |
|---|---|---|---|
| 1 | `profiles.id`, `locations.id`, `products.id`, `suppliers.id` sind `uuid` | Fremdschlüssel aller neuen Tabellen | Typen der FKs anpassen |
| 2 | `profiles.role` ist `'admin'` für die Geschäftsleitung | `bigi_is_admin()` | Funktion anpassen |
| 3 | keine der ~40 neuen Tabellen existiert bereits (Liste in Abfrage 18) | Vorabprüfung | abgleichen und aus der Migration entfernen |
| 4 | die Einkaufspreisspalte in `products` heißt `purchase_price` | `bigi_recipe_cost` | `company_settings.products.cost_column` anpassen (keine Codeänderung) |
| 5 | `locations.name` enthält „Bistro“/„Backificio“ und „Gigi“ | Tischplan-Seed | `select bigi_seed_floor_plan('<uuid>', 'bistro' \| 'gigis')` ausführen |
| 6 | Signaturen von `move_stock` / `apply_stock_movement` | KI-Aktion `stock_movement` (noch nicht angebunden) | Zweig in `bigi_execute_action` umsetzen |
| 7 | die Views `stock_alerts`, `inventory_dashboard`, … nutzen `security_invoker` oder sind geschützt | Dashboard und KI-Tools | siehe SICHERHEIT.md, „Bestehende Views“ |
| 8 | wie Mitarbeitende heute mit Standorten verknüpft sind (z. B. `profiles.location_id`) | `employee_locations` | bestehende Daten nach `employee_locations` übernehmen |
| 9 | der Storage-Bucket für Dokumente ist privat mit rollenbasierten Policies | BIGI Vision | vor dem Freischalten von Uploads für Mitarbeitende korrigieren |

## Bestehende Daten → neue Module verknüpfen

Nach dem Einspielen für jede Person, die die App nutzt:

```sql
insert into employee_profiles (profile_id, first_name, last_name) values ('<auth user uuid>', 'Vorname', 'Nachname') returning id;
insert into employee_locations (employee_id, location_id, is_primary) values ('<employee id>', '<location id>', true);
-- Start-Berechtigungen laut Blueprint (§4.3)
insert into user_permissions (profile_id, permission, location_id)
select '<auth user uuid>', code, null from permission_catalog where default_for_employees;
```

Hinweis zur Übersetzung: Abwesenheitsarten und Allergene werden auf Deutsch gespeichert (siehe ARCHITEKTUR.md).
Falls im bestehenden Projekt bereits italienische Werte existieren, diese beim Übernehmen umschlüsseln.
