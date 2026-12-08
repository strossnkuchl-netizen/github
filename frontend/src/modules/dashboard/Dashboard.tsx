import { Link } from "react-router-dom";
import { DataTable, Notice, PageHeader, Spinner, Stat } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { supabase } from "@/services/supabase";
import { useAccess } from "@/security/AccessContext";
import { addDays, mondayOf, romeDate, romeToIso } from "@/utils/time";

/** Counts rows of a source the user may not have: null = not available (never shown as zero). */
async function safeCount(view: string, filter?: (q: any) => any): Promise<number | null> {
  let q = supabase.from(view).select("*", { count: "exact", head: true });
  if (filter) q = filter(q);
  const { count, error } = await q;
  return error ? null : count ?? 0;
}

const show = (n: number | null) => (n === null ? "k. A." : n);
const PLAN_LABEL: Record<string, string> = { draft: "Entwurf", proposed: "Vorgeschlagen", approved: "Freigegeben", published: "Veröffentlicht", archived: "Archiviert" };

export function Dashboard() {
  const { access } = useAccess();
  return access?.is_admin ? <ExecutiveDashboard /> : <StaffDashboard />;
}

function ExecutiveDashboard() {
  const today = romeDate();
  const { data: locations } = useLocations();

  const kpi = useAsync(async () => {
    const from = romeToIso(today, "00:00");
    const to = romeToIso(addDays(today, 1), "00:00");
    const [reservations, lowStock, expiring, proposals, plans] = await Promise.all([
      safeCount("reservations", (q) => q.gte("starts_at", from).lt("starts_at", to).in("status", ["requested", "confirmed", "seated"])),
      safeCount("stock_alerts"),
      safeCount("bigi_expiring_batches"),
      safeCount("ai_action_proposals", (q) => q.eq("status", "pending")),
      supabase.from("weekly_staff_plans").select("location_id, status, version").eq("week_start", mondayOf(today)),
    ]);
    return { reservations, lowStock, expiring, proposals, plans: plans.data ?? [] };
  }, [today]);

  const vip = useAsync(async () => {
    const rows = await Promise.all((locations ?? []).map(async (l) => {
      const { data } = await supabase.rpc("bigi_floor_status", { p_location: l.id, p_at: new Date().toISOString() });
      return ((data ?? []) as { state: string; guest_name: string; code: string; starts_at: string }[])
        .filter((t) => t.state === "vip").map((t) => ({ ...t, location: l.name }));
    }));
    return rows.flat();
  }, [locations]);

  const income = useAsync(async () => unwrap(await supabase.from("company_monthly_income_statement").select("*").limit(3)) as Record<string, unknown>[], []);

  return (
    <>
      <PageHeader title="Geschäftsleitung" subtitle={new Intl.DateTimeFormat("de-DE", { dateStyle: "full", timeZone: "Europe/Rome" }).format(new Date())}
        actions={<Link to="/ai" className="btn-primary">BIGI fragen</Link>} />
      {kpi.loading ? <Spinner /> : kpi.error ? <Notice>{kpi.error}</Notice> : kpi.data && (
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <Stat label="Reservierungen heute" value={show(kpi.data.reservations)} hint="Beide Standorte" />
          <Stat label="Unter Mindestbestand" value={show(kpi.data.lowStock)} tone={kpi.data.lowStock ? "danger" : "ok"} hint="Quelle: stock_alerts" />
          <Stat label="Ablaufende Chargen" value={show(kpi.data.expiring)} tone={kpi.data.expiring ? "danger" : "ok"} hint="Innerhalb von 7 Tagen" />
          <Stat label="KI-Vorschläge" value={show(kpi.data.proposals)} hint="Warten auf Bestätigung" />
        </div>
      )}

      <div className="mt-6 grid gap-4 lg:grid-cols-2">
        <section className="card">
          <h2 className="h2 mb-3">VIP-Gäste im Anmarsch</h2>
          {vip.loading ? <Spinner /> : !vip.data?.length ? <p className="text-sm text-muted">Keine VIPs in den nächsten Stunden.</p> : (
            <ul className="space-y-2 text-sm">
              {vip.data.map((v) => (
                <li key={v.location + v.code} className="flex justify-between">
                  <span><span className="chip border-gold text-gold">VIP</span> {v.guest_name}</span>
                  <span className="text-muted">{v.location} · {v.code}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
        <section className="card">
          <h2 className="h2 mb-3">Schichtplan der Woche</h2>
          {kpi.data?.plans.length ? (
            <ul className="space-y-1 text-sm">
              {kpi.data.plans.map((p, i) => (
                <li key={i} className="flex justify-between">
                  <span>{locations?.find((l) => l.id === p.location_id)?.name ?? "Beide Standorte"} · v{p.version}</span>
                  <span className={p.status === "published" ? "text-ok" : "text-muted"}>{PLAN_LABEL[p.status] ?? p.status}</span>
                </li>
              ))}
            </ul>
          ) : <p className="text-sm text-muted">Kein Plan für diese Woche. <Link className="text-gold underline" to="/personal">Anlegen</Link></p>}
        </section>
      </div>

      <section className="card mt-6">
        <h2 className="h2">Betriebliche Erfolgsrechnung</h2>
        <p className="mb-3 text-xs text-muted">Quelle: View company_monthly_income_statement. Betriebsergebnis, kein testierter buchhalterischer Gewinn.</p>
        {income.loading ? <Spinner /> : income.error ? <Notice kind="info">Daten nicht verfügbar: {income.error}</Notice> : <DataTable rows={income.data ?? []} />}
      </section>
    </>
  );
}

function StaffDashboard() {
  const { can } = useAccess();
  const { data: locations, loading } = useLocations();
  return (
    <>
      <PageHeader title="Gutes Gelingen" subtitle={locations?.map((l) => l.name).join(" · ")} />
      {loading ? <Spinner /> : (
        <div className="grid grid-cols-2 gap-3 md:grid-cols-3">
          {can("warehouse.read") && <Link to="/lager" className="card hover:border-gold"><div className="h2">Lager</div><p className="text-sm text-muted">Bestände, Wareneingang und -ausgang</p></Link>}
          {can("reservations.manage") && <Link to="/reservierungen" className="card hover:border-gold"><div className="h2">Reservierungen</div><p className="text-sm text-muted">Heute und die nächsten Tage</p></Link>}
          {(can("reservations.manage") || can("floor_plan.edit")) && <Link to="/tischplaene" className="card hover:border-gold"><div className="h2">Tischplan</div><p className="text-sm text-muted">Status der Tische</p></Link>}
          {can("shifts.view_own") && <Link to="/personal" className="card hover:border-gold"><div className="h2">Meine Schichten</div><p className="text-sm text-muted">Veröffentlichte Schichten</p></Link>}
        </div>
      )}
    </>
  );
}
