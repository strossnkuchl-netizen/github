import type { ReactNode } from "react";
import type { Location } from "@/types/domain";

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: string; actions?: ReactNode }) {
  return (
    <div className="mb-6 flex flex-wrap items-end justify-between gap-3">
      <div>
        <h1 className="h1">{title}</h1>
        {subtitle && <p className="mt-1 text-sm text-muted">{subtitle}</p>}
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  );
}

export function Spinner({ label = "Wird geladen…" }: { label?: string }) {
  return (
    <div role="status" className="flex items-center gap-2 py-6 text-sm text-muted">
      <span className="h-4 w-4 animate-spin rounded-full border-2 border-gold border-t-transparent" />
      {label}
    </div>
  );
}

export function Notice({ kind = "error", children }: { kind?: "error" | "info" | "ok"; children: ReactNode }) {
  const cls = { error: "border-danger/50 text-danger", info: "border-info/50 text-info", ok: "border-ok/50 text-ok" }[kind];
  return <div role={kind === "error" ? "alert" : "status"} className={`rounded-lg border bg-surface px-3 py-2 text-sm ${cls}`}>{children}</div>;
}

export function Empty({ children }: { children: ReactNode }) {
  return <p className="py-6 text-center text-sm text-muted">{children}</p>;
}

export function LocationSelect({ locations, value, onChange, allowAll = false }: {
  locations: Location[]; value: string; onChange: (id: string) => void; allowAll?: boolean;
}) {
  return (
    <select className="input w-auto" value={value} onChange={(e) => onChange(e.target.value)} aria-label="Standort">
      {allowAll && <option value="">Alle Standorte</option>}
      {locations.map((l) => <option key={l.id} value={l.id}>{l.name}</option>)}
    </select>
  );
}

/** Renders any rows generically (used for existing analytical views whose columns vary). */
export function DataTable({ rows, max = 50 }: { rows: Record<string, unknown>[]; max?: number }) {
  if (!rows.length) return <Empty>Keine Daten verfügbar.</Empty>;
  const cols = Object.keys(rows[0]).filter((c) => !c.endsWith("_id") && c !== "id");
  const fmt = (v: unknown) => {
    if (v === null || v === undefined) return <span className="text-muted">—</span>;
    if (typeof v === "number") return v.toLocaleString("de-DE", { maximumFractionDigits: 2 });
    if (typeof v === "boolean") return v ? "ja" : "nein";
    if (typeof v === "object") return JSON.stringify(v);
    return String(v);
  };
  return (
    <div className="overflow-x-auto">
      <table className="table">
        <thead><tr>{cols.map((c) => <th key={c}>{c.replace(/_/g, " ")}</th>)}</tr></thead>
        <tbody>
          {rows.slice(0, max).map((r, i) => (
            <tr key={i}>{cols.map((c) => <td key={c} className={typeof r[c] === "number" ? "text-right tabular-nums" : ""}>{fmt(r[c])}</td>)}</tr>
          ))}
        </tbody>
      </table>
      {rows.length > max && <p className="mt-2 text-xs text-muted">{max} von {rows.length} Zeilen angezeigt.</p>}
    </div>
  );
}

export function Stat({ label, value, hint, tone = "gold" }: { label: string; value: ReactNode; hint?: string; tone?: "gold" | "danger" | "ok" | "gigis" }) {
  const toneCls = { gold: "text-gold", danger: "text-danger", ok: "text-ok", gigis: "text-gigis" }[tone];
  return (
    <div className="card">
      <div className="label">{label}</div>
      <div className={`mt-1 text-3xl font-semibold tabular-nums tracking-tight ${toneCls}`}>{value}</div>
      {hint && <div className="mt-1 text-xs text-muted">{hint}</div>}
    </div>
  );
}
