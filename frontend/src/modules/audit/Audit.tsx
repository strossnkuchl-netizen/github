import { Fragment, useState } from "react";
import { Empty, Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { supabase } from "@/services/supabase";
import { formatDateTime } from "@/utils/time";

interface AuditRow {
  id: string; occurred_at: string; actor_id: string | null; actor_role: string | null; action: string; entity: string;
  entity_id: string | null; origin: string; outcome: string; before_data: unknown; after_data: unknown;
}

export function Audit() {
  const [entity, setEntity] = useState("");
  const [origin, setOrigin] = useState("");
  const [open, setOpen] = useState<string | null>(null);
  const rows = useAsync(async () => {
    let q = supabase.from("audit_logs").select("*").order("occurred_at", { ascending: false }).limit(200);
    if (entity) q = q.eq("entity", entity);
    if (origin) q = q.eq("origin", origin);
    return unwrap(await q) as AuditRow[];
  }, [entity, origin]);

  return (
    <>
      <PageHeader title="Audit" subtitle="Storico append-only delle operazioni significative"
        actions={<>
          <input className="input w-auto" placeholder="Entità (es. reservations)" value={entity} onChange={(e) => setEntity(e.target.value.trim())} />
          <select className="input w-auto" value={origin} onChange={(e) => setOrigin(e.target.value)} aria-label="Origine">
            <option value="">Tutte le origini</option><option value="manual">Manuale</option><option value="ai">AI</option><option value="system">Sistema</option>
          </select>
        </>} />
      <section className="card overflow-x-auto">
        {rows.loading ? <Spinner /> : rows.error ? <Notice>{rows.error}</Notice> : !rows.data?.length ? <Empty>Nessun evento.</Empty> : (
          <table className="table">
            <thead><tr><th>Quando</th><th>Operazione</th><th>Entità</th><th>Ruolo</th><th>Origine</th><th>Esito</th></tr></thead>
            <tbody>
              {rows.data.map((r) => (
                <Fragment key={r.id}>
                  <tr className="cursor-pointer hover:bg-raised" onClick={() => setOpen(open === r.id ? null : r.id)}>
                    <td className="whitespace-nowrap tabular-nums">{formatDateTime(r.occurred_at)}</td>
                    <td>{r.action}</td>
                    <td>{r.entity}</td>
                    <td>{r.actor_role ?? "—"}</td>
                    <td>{r.origin === "ai" ? <span className="chip border-copper text-copper">AI</span> : r.origin}</td>
                    <td className={r.outcome === "success" ? "text-ok" : "text-danger"}>{r.outcome}</td>
                  </tr>
                  {open === r.id && (
                    <tr><td colSpan={6}>
                      <div className="grid gap-2 md:grid-cols-2">
                        <pre className="overflow-x-auto rounded bg-raised p-2 text-xs">{JSON.stringify(r.before_data, null, 2) ?? "—"}</pre>
                        <pre className="overflow-x-auto rounded bg-raised p-2 text-xs">{JSON.stringify(r.after_data, null, 2) ?? "—"}</pre>
                      </div>
                    </td></tr>
                  )}
                </Fragment>
              ))}
            </tbody>
          </table>
        )}
      </section>
    </>
  );
}
