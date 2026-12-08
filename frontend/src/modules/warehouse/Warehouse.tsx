import { useEffect, useState } from "react";
import { DataTable, LocationSelect, Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { useAccess } from "@/security/AccessContext";
import { supabase } from "@/services/supabase";

// Nur zusätzliche Absicherung: Maßgeblich ist die Regel, dass für Personal freigegebene Views
// keine Einkaufspreise enthalten dürfen (siehe docs/SICHERHEIT.md, „Bestehende Views“).
const FINANCIAL = /(price|prezzo|cost|costo|value|valore|margin|importo|amount|total)/i;
const stripFinancial = (rows: Record<string, unknown>[]) =>
  rows.map((r) => Object.fromEntries(Object.entries(r).filter(([k]) => !FINANCIAL.test(k))));

export function Warehouse() {
  const { access } = useAccess();
  const { data: locations } = useLocations();
  const [location, setLocation] = useState("");
  useEffect(() => { if (!location && locations?.length) setLocation(locations[0].id); }, [locations, location]);

  const load = (view: string) => async () => {
    const rows = unwrap(await supabase.from(view).select("*").limit(500)) as Record<string, unknown>[];
    const scoped = rows.filter((r) => !("location_id" in r) || !location || r.location_id === location);
    return access?.is_admin ? scoped : stripFinancial(scoped);
  };
  const alerts = useAsync(load("stock_alerts"), [location, access]);
  const inventory = useAsync(load("inventory_dashboard"), [location, access]);
  const expiring = useAsync(load("bigi_expiring_batches"), [location, access]);

  return (
    <>
      <PageHeader title="Lager" actions={locations && <LocationSelect locations={locations} value={location} onChange={setLocation} />} />
      <div className="mb-4">
        <Notice kind="info">
          Wareneingang, -ausgang und Umlagerungen werden an die bestehenden Funktionen <code>move_stock</code> / <code>apply_stock_movement</code> angebunden,
          sobald ihre Signaturen erfasst sind (docs/INVENTUR.md). Bis dahin den produktiven Ablauf verwenden.
        </Notice>
      </div>
      {[["Unter Mindestbestand", alerts], ["Ablaufende Chargen (7 Tage)", expiring], ["Bestände", inventory]].map(([title, q]) => {
        const s = q as typeof alerts;
        return (
          <section key={title as string} className="card mb-4">
            <h2 className="h2 mb-3">{title as string}</h2>
            {s.loading ? <Spinner /> : s.error ? <Notice kind="info">Nicht verfügbar: {s.error}</Notice> : <DataTable rows={s.data ?? []} />}
          </section>
        );
      })}
    </>
  );
}
