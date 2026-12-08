import { useState, type FormEvent } from "react";
import { Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { errorMessage, supabase } from "@/services/supabase";

interface Profile { id: string; role: string; full_name?: string | null; email?: string | null }
interface Grant { id: string; profile_id: string; permission: string; location_id: string | null; granted_at: string }
interface Catalog { code: string; label: string; description: string | null; default_for_employees: boolean }

export function Settings() {
  const { data: locations } = useLocations();
  const [message, setMessage] = useState<{ kind: "ok" | "error"; text: string } | null>(null);

  const data = useAsync(async () => {
    const [profiles, grants, catalog, employees, settings] = await Promise.all([
      supabase.from("profiles").select("*"),
      supabase.from("user_permissions").select("*").is("revoked_at", null),
      supabase.from("permission_catalog").select("*").order("code"),
      supabase.from("employee_profiles").select("id, profile_id, first_name, last_name, active, employee_locations(location_id, active)").order("last_name"),
      supabase.from("company_settings").select("key, value, description").order("key"),
    ]);
    return {
      profiles: unwrap(profiles) as Profile[], grants: unwrap(grants) as Grant[], catalog: unwrap(catalog) as Catalog[],
      employees: unwrap(employees) as { id: string; profile_id: string | null; first_name: string; last_name: string; active: boolean; employee_locations: { location_id: string; active: boolean }[] }[],
      settings: unwrap(settings) as { key: string; value: unknown; description: string | null }[],
    };
  }, []);

  async function run(p: PromiseLike<{ error: unknown }>, ok: string) {
    const { error } = await p;
    setMessage(error ? { kind: "error", text: errorMessage(error) } : { kind: "ok", text: ok });
    if (!error) void data.reload();
  }

  const locName = (id: string | null) => (id ? locations?.find((l) => l.id === id)?.name ?? "?" : "Alle zugeordneten Standorte");

  if (data.loading) return <Spinner />;
  if (data.error || !data.data) return <Notice>{data.error}</Notice>;
  const d = data.data;

  return (
    <>
      <PageHeader title="Einstellungen" subtitle="Rollen, Berechtigungen, Personal und Unternehmensparameter" />
      {message && <div className="mb-4"><Notice kind={message.kind}>{message.text}</Notice></div>}

      <section className="card mb-6">
        <h2 className="h2 mb-1">Benutzer und Berechtigungen</h2>
        <p className="mb-4 text-xs text-muted">Finanzdaten können Mitarbeitenden nie freigegeben werden: Sie sind der Rolle Geschäftsleitung vorbehalten.</p>
        <div className="space-y-4">
          {d.profiles.map((p) => {
            const emp = d.employees.find((e) => e.profile_id === p.id);
            const grants = d.grants.filter((g) => g.profile_id === p.id);
            return (
              <div key={p.id} className="rounded-lg border border-line p-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div>
                    <div className="font-medium">{p.full_name ?? (emp ? `${emp.first_name} ${emp.last_name}` : p.email ?? p.id.slice(0, 8))}</div>
                    <div className="text-xs text-muted">
                      {p.role === "admin" ? "Geschäftsleitung" : "Mitarbeiter"}
                      {emp && ` · Standorte: ${emp.employee_locations.filter((l) => l.active).map((l) => locName(l.location_id)).join(", ") || "keine"}`}
                      {!emp && p.role !== "admin" && " · keine Personalkarte verknüpft"}
                    </div>
                  </div>
                </div>
                {p.role !== "admin" && (
                  <>
                    <div className="mt-2 flex flex-wrap gap-1">
                      {grants.map((g) => (
                        <span key={g.id} className="chip border-gold/50">
                          {d.catalog.find((c) => c.code === g.permission)?.label ?? g.permission} · {locName(g.location_id)}
                          <button className="text-danger" aria-label="Entziehen" onClick={() => void run(supabase.from("user_permissions").update({ revoked_at: new Date().toISOString() }).eq("id", g.id), "Berechtigung entzogen")}>×</button>
                        </span>
                      ))}
                    </div>
                    <GrantForm catalog={d.catalog} locations={locations ?? []} onGrant={(permission, location) =>
                      void run(supabase.from("user_permissions").insert({ profile_id: p.id, permission, location_id: location || null }), "Berechtigung erteilt")} />
                  </>
                )}
              </div>
            );
          })}
        </div>
      </section>

      <section className="card mb-6">
        <h2 className="h2 mb-3">Personalkarten</h2>
        <EmployeeForm profiles={d.profiles.filter((p) => !d.employees.some((e) => e.profile_id === p.id))} locations={locations ?? []}
          onCreate={async (emp, location) => {
            const { data: created, error } = await supabase.from("employee_profiles").insert(emp).select("id").single();
            if (error) return setMessage({ kind: "error", text: errorMessage(error) });
            if (location) await run(supabase.from("employee_locations").insert({ employee_id: created.id, location_id: location, is_primary: true }), "Mitarbeiter angelegt");
            else void data.reload();
          }} />
      </section>

      <section className="card">
        <h2 className="h2 mb-3">Parameter</h2>
        <table className="table">
          <thead><tr><th>Schlüssel</th><th>Wert</th><th>Beschreibung</th></tr></thead>
          <tbody>
            {d.settings.map((s) => (
              <tr key={s.key}>
                <td className="font-mono text-xs">{s.key}</td>
                <td>
                  <input className="input py-1" defaultValue={JSON.stringify(s.value)} onBlur={(e) => {
                    let value: unknown;
                    try { value = JSON.parse(e.target.value); } catch { return setMessage({ kind: "error", text: "Ungültiger JSON-Wert" }); }
                    if (JSON.stringify(value) !== JSON.stringify(s.value)) void run(supabase.from("company_settings").update({ value }).eq("key", s.key), "Parameter aktualisiert");
                  }} />
                </td>
                <td className="text-muted">{s.description}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </section>
    </>
  );
}

function GrantForm({ catalog, locations, onGrant }: { catalog: Catalog[]; locations: { id: string; name: string }[]; onGrant: (p: string, l: string) => void }) {
  const [permission, setPermission] = useState(catalog[0]?.code ?? "");
  const [location, setLocation] = useState("");
  return (
    <div className="mt-2 flex flex-wrap gap-2">
      <select className="input w-auto py-1" value={permission} onChange={(e) => setPermission(e.target.value)} aria-label="Berechtigung">
        {catalog.map((c) => <option key={c.code} value={c.code}>{c.label}</option>)}
      </select>
      <select className="input w-auto py-1" value={location} onChange={(e) => setLocation(e.target.value)} aria-label="Standort">
        <option value="">Alle zugeordneten Standorte</option>
        {locations.map((l) => <option key={l.id} value={l.id}>{l.name}</option>)}
      </select>
      <button className="btn-ghost py-1" onClick={() => onGrant(permission, location)}>Erteilen</button>
    </div>
  );
}

function EmployeeForm({ profiles, locations, onCreate }: {
  profiles: Profile[]; locations: { id: string; name: string }[];
  onCreate: (emp: { first_name: string; last_name: string; role_title: string | null; profile_id: string | null }, location: string) => void;
}) {
  const [f, setF] = useState({ first_name: "", last_name: "", role_title: "", profile_id: "", location: locations[0]?.id ?? "" });
  const submit = (e: FormEvent) => {
    e.preventDefault();
    onCreate({ first_name: f.first_name, last_name: f.last_name, role_title: f.role_title || null, profile_id: f.profile_id || null }, f.location);
    setF({ ...f, first_name: "", last_name: "", role_title: "" });
  };
  return (
    <form onSubmit={submit} className="grid gap-2 sm:grid-cols-6">
      <input className="input sm:col-span-1" placeholder="Vorname" required value={f.first_name} onChange={(e) => setF({ ...f, first_name: e.target.value })} />
      <input className="input sm:col-span-1" placeholder="Nachname" required value={f.last_name} onChange={(e) => setF({ ...f, last_name: e.target.value })} />
      <input className="input sm:col-span-1" placeholder="Funktion" value={f.role_title} onChange={(e) => setF({ ...f, role_title: e.target.value })} />
      <select className="input sm:col-span-1" value={f.location} onChange={(e) => setF({ ...f, location: e.target.value })} aria-label="Hauptstandort">
        <option value="">Kein Standort</option>
        {locations.map((l) => <option key={l.id} value={l.id}>{l.name}</option>)}
      </select>
      <select className="input sm:col-span-1" value={f.profile_id} onChange={(e) => setF({ ...f, profile_id: e.target.value })} aria-label="Account app">
        <option value="">Ohne App-Zugang</option>
        {profiles.filter((p) => p.role !== "admin").map((p) => <option key={p.id} value={p.id}>{p.full_name ?? p.email ?? p.id.slice(0, 8)}</option>)}
      </select>
      <button className="btn-primary sm:col-span-1">Hinzufügen</button>
    </form>
  );
}
