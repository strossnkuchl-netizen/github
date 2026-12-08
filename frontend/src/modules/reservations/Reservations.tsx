import { useEffect, useState, type FormEvent } from "react";
import { Empty, LocationSelect, Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { errorMessage, supabase } from "@/services/supabase";
import type { Reservation } from "@/types/domain";
import { addDays, formatDay, romeDate, romeTime, romeToIso } from "@/utils/time";

interface FreeTable { table_id: string; code: string; area_name: string; area_kind: string; seats: number }

const STATUS: Record<string, string> = {
  requested: "Angefragt", confirmed: "Bestätigt", seated: "Am Tisch", completed: "Abgeschlossen", cancelled: "Storniert", no_show: "Nicht erschienen",
};

export function Reservations() {
  const { data: locations } = useLocations();
  const [location, setLocation] = useState("");
  const [date, setDate] = useState(romeDate());
  const [creating, setCreating] = useState(false);
  useEffect(() => { if (!location && locations?.length) setLocation(locations[0].id); }, [locations, location]);

  const list = useAsync(async () => {
    if (!location) return [];
    return unwrap(await supabase.from("reservations")
      .select("*, reservation_tables(restaurant_tables(code))")
      .eq("location_id", location)
      .gte("starts_at", romeToIso(date, "00:00")).lt("starts_at", romeToIso(addDays(date, 1), "00:00"))
      .order("starts_at")) as Reservation[];
  }, [location, date]);

  async function setStatus(r: Reservation, status: string) {
    const res = status === "cancelled"
      ? await supabase.rpc("bigi_cancel_reservation", { p_reservation_id: r.id, p_reason: null })
      : await supabase.from("reservations").update({ status }).eq("id", r.id);
    if (res.error) alert(errorMessage(res.error));
    void list.reload();
  }

  const active = (list.data ?? []).filter((r) => !["cancelled", "no_show"].includes(r.status));
  const covers = active.reduce((s, r) => s + r.party_size, 0);

  return (
    <>
      <PageHeader title="Reservierungen" subtitle={`${active.length} Reservierungen · ${covers} Gedecke · ${formatDay(date, { dateStyle: "full" })}`}
        actions={<>
          {locations && <LocationSelect locations={locations} value={location} onChange={setLocation} />}
          <input type="date" className="input w-auto" value={date} onChange={(e) => setDate(e.target.value)} aria-label="Datum" />
          <button className="btn-primary" onClick={() => setCreating(true)}>Neu</button>
        </>} />

      {creating && location && (
        <NewReservation location={location} date={date} onDone={() => { setCreating(false); void list.reload(); }} onCancel={() => setCreating(false)} />
      )}

      <section className="card">
        {list.loading ? <Spinner /> : list.error ? <Notice>{list.error}</Notice> : !list.data?.length ? <Empty>Keine Reservierungen für dieses Datum.</Empty> : (
          <div className="overflow-x-auto">
            <table className="table">
              <thead><tr><th>Uhrzeit</th><th>Gast</th><th>Pers.</th><th>Tische</th><th>Status</th><th>Notizen</th><th /></tr></thead>
              <tbody>
                {list.data.map((r) => (
                  <tr key={r.id} className={r.status === "cancelled" ? "opacity-50" : ""}>
                    <td className="tabular-nums">{romeTime(r.starts_at)}–{romeTime(r.ends_at)}</td>
                    <td className="font-medium">{r.guest_name}</td>
                    <td>{r.party_size}</td>
                    <td>{r.reservation_tables?.map((t) => t.restaurant_tables?.code).join(" + ") || "—"}</td>
                    <td>{STATUS[r.status] ?? r.status}</td>
                    <td className="max-w-[16rem] text-muted">{[r.special_requests, r.notes].filter(Boolean).join(" · ")}</td>
                    <td className="whitespace-nowrap text-right">
                      {r.status === "confirmed" && <button className="btn-ghost px-2 py-1" onClick={() => void setStatus(r, "seated")}>Am Tisch</button>}
                      {r.status === "seated" && <button className="btn-ghost px-2 py-1" onClick={() => void setStatus(r, "completed")}>Abgeschlossen</button>}
                      {["requested", "confirmed"].includes(r.status) && <button className="btn-danger ml-1 px-2 py-1" onClick={() => confirm("Reservierung stornieren?") && void setStatus(r, "cancelled")}>Stornieren</button>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </>
  );
}

function NewReservation({ location, date, onDone, onCancel }: { location: string; date: string; onDone: () => void; onCancel: () => void }) {
  const [form, setForm] = useState({ guest_name: "", guest_phone: "", party_size: 2, date, time: "20:00", duration: 120, special_requests: "" });
  const [tables, setTables] = useState<FreeTable[] | null>(null);
  const [selected, setSelected] = useState<string[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const set = (k: keyof typeof form, v: string | number) => { setForm((f) => ({ ...f, [k]: v })); setTables(null); setSelected([]); };

  async function search() {
    setError(null);
    const start = romeToIso(form.date, form.time);
    const end = new Date(Date.parse(start) + form.duration * 60000).toISOString();
    const { data, error } = await supabase.rpc("bigi_find_available_tables", { p_location: location, p_starts_at: start, p_ends_at: end, p_party_size: form.party_size });
    if (error) return setError(errorMessage(error));
    setTables(data as FreeTable[]);
  }

  const seats = (tables ?? []).filter((t) => selected.includes(t.table_id)).reduce((s, t) => s + t.seats, 0);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const { error } = await supabase.rpc("bigi_create_reservation", {
      p_location: location, p_starts_at: romeToIso(form.date, form.time), p_party_size: form.party_size,
      p_table_ids: selected, p_guest_name: form.guest_name, p_duration_minutes: form.duration,
      p_guest_phone: form.guest_phone || null, p_special_requests: form.special_requests || null,
      p_idempotency_key: crypto.randomUUID(),
    });
    setBusy(false);
    if (error) return setError(errorMessage(error));
    onDone();
  }

  return (
    <form onSubmit={submit} className="card mb-6 space-y-4">
      <h2 className="h2">Neue Reservierung</h2>
      <div className="grid gap-3 sm:grid-cols-3">
        <div><label className="label">Gast</label><input className="input" required maxLength={120} value={form.guest_name} onChange={(e) => set("guest_name", e.target.value)} /></div>
        <div><label className="label">Telefon</label><input className="input" type="tel" value={form.guest_phone} onChange={(e) => set("guest_phone", e.target.value)} /></div>
        <div><label className="label">Personen</label><input className="input" type="number" min={1} max={200} required value={form.party_size} onChange={(e) => set("party_size", Number(e.target.value))} /></div>
        <div><label className="label">Datum</label><input className="input" type="date" required value={form.date} onChange={(e) => set("date", e.target.value)} /></div>
        <div><label className="label">Uhrzeit</label><input className="input" type="time" required step={900} value={form.time} onChange={(e) => set("time", e.target.value)} /></div>
        <div><label className="label">Dauer (Min.)</label><input className="input" type="number" min={15} max={720} step={15} value={form.duration} onChange={(e) => set("duration", Number(e.target.value))} /></div>
      </div>
      <div><label className="label">Besondere Wünsche</label><input className="input" value={form.special_requests} onChange={(e) => setForm((f) => ({ ...f, special_requests: e.target.value }))} /></div>

      <div className="flex flex-wrap items-center gap-2">
        <button type="button" className="btn-ghost" onClick={() => void search()}>Verfügbarkeit prüfen</button>
        {tables && <span className="text-sm text-muted">{tables.length} freie Tische · {seats} Plätze ausgewählt</span>}
      </div>
      {tables && (
        <div className="flex flex-wrap gap-2">
          {tables.map((t) => {
            const on = selected.includes(t.table_id);
            return (
              <button type="button" key={t.table_id} aria-pressed={on}
                onClick={() => setSelected((s) => on ? s.filter((x) => x !== t.table_id) : [...s, t.table_id])}
                className={`chip px-3 py-1.5 ${on ? "border-gold bg-gold/15 text-gold" : "border-line text-ink"}`}>
                {t.code} · {t.seats} Pl. · {t.area_kind === "outdoor" ? "außen" : "innen"}
              </button>
            );
          })}
        </div>
      )}
      {error && <Notice>{error}</Notice>}
      <div className="flex gap-2">
        <button className="btn-primary" disabled={busy || !selected.length || seats < form.party_size}>Reservierung bestätigen</button>
        <button type="button" className="btn-ghost" onClick={onCancel}>Abbrechen</button>
      </div>
      {selected.length > 0 && seats < form.party_size && <p className="text-xs text-danger">Zu wenig Plätze: weitere Tische zusammenstellen.</p>}
    </form>
  );
}
