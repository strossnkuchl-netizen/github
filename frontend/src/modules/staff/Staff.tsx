import { useEffect, useMemo, useState, type FormEvent } from "react";
import { Empty, LocationSelect, Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { useAccess } from "@/security/AccessContext";
import { errorMessage, supabase } from "@/services/supabase";
import type { Employee, Shift, StaffPlan, ValidationIssue } from "@/types/domain";
import { addDays, formatDay, minutesToHours, mondayOf, romeDate, romeTime, romeToIso } from "@/utils/time";

const PLAN_STATUS: Record<StaffPlan["status"], string> = {
  draft: "Entwurf", proposed: "Vorgeschlagen (KI)", approved: "Freigegeben", published: "Veröffentlicht", archived: "Archiviert",
};

export function Staff() {
  const { access } = useAccess();
  return access?.is_admin ? <StaffPlanner /> : <MyShifts />;
}

/** "18:00"–"02:00" → endet am Folgetag (Nachtschicht). */
export function shiftRange(date: string, start: string, end: string) {
  const startsAt = romeToIso(date, start);
  const endsAt = romeToIso(end <= start ? addDays(date, 1) : date, end);
  return { startsAt, endsAt };
}

function StaffPlanner() {
  const { data: locations } = useLocations();
  const [location, setLocation] = useState("");
  const [week, setWeek] = useState(mondayOf(addDays(romeDate(), 7)));
  const [planId, setPlanId] = useState("");
  const [issues, setIssues] = useState<ValidationIssue[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [adding, setAdding] = useState<{ employee: string; date: string } | null>(null);
  useEffect(() => { if (!location && locations?.length) setLocation(locations[0].id); }, [locations, location]);
  const days = useMemo(() => Array.from({ length: 7 }, (_, i) => addDays(week, i)), [week]);

  const plans = useAsync(async () => {
    if (!location) return [];
    return unwrap(await supabase.from("weekly_staff_plans").select("*").eq("week_start", week)
      .or(`location_id.eq.${location},location_id.is.null`).order("version", { ascending: false })) as StaffPlan[];
  }, [location, week]);
  useEffect(() => { setPlanId(plans.data?.find((p) => p.status !== "archived")?.id ?? plans.data?.[0]?.id ?? ""); setIssues(null); }, [plans.data]);
  const plan = plans.data?.find((p) => p.id === planId);

  const people = useAsync(async () => {
    if (!location) return { employees: [] as Employee[], contracts: new Map<string, number>() };
    const emps = unwrap(await supabase.from("employee_profiles").select("*, employee_locations!inner(location_id, active)")
      .eq("active", true).eq("employee_locations.location_id", location).eq("employee_locations.active", true).order("last_name")) as Employee[];
    const contracts = unwrap(await supabase.from("employee_contracts").select("employee_id, weekly_hours, valid_from, valid_to")
      .lte("valid_from", addDays(week, 6)).or(`valid_to.is.null,valid_to.gte.${week}`)) as { employee_id: string; weekly_hours: number }[];
    return { employees: emps, contracts: new Map(contracts.map((c) => [c.employee_id, Number(c.weekly_hours)])) };
  }, [location, week]);

  const detail = useAsync(async () => {
    if (!planId) return { shifts: [] as Shift[], targets: new Map<string, number>() };
    const shifts = unwrap(await supabase.from("employee_shifts").select("*").eq("plan_id", planId).not("status", "in", "(cancelled,swapped)").order("starts_at")) as Shift[];
    const targets = unwrap(await supabase.from("weekly_staff_plan_targets").select("employee_id, target_hours").eq("plan_id", planId)) as { employee_id: string; target_hours: number | null }[];
    return { shifts, targets: new Map(targets.filter((t) => t.target_hours !== null).map((t) => [t.employee_id, Number(t.target_hours)])) };
  }, [planId]);

  const editable = plan && ["draft", "proposed", "approved"].includes(plan.status);

  async function act(fn: () => PromiseLike<{ error: unknown }>, after?: () => void) {
    setError(null);
    const { error } = await fn();
    if (error) setError(errorMessage(error));
    else after?.();
  }

  const createPlan = () => act(
    () => supabase.from("weekly_staff_plans").insert({ location_id: location, week_start: week, version: (plans.data?.[0]?.version ?? 0) + 1 }),
    () => void plans.reload());
  const setStatus = (status: string) => act(() => supabase.rpc("bigi_set_staff_plan_status_rpc", { p_plan_id: planId, p_status: status }), () => void plans.reload());
  const newVersion = () => act(async () => {
    const res = await supabase.rpc("bigi_clone_staff_plan", { p_plan_id: planId });
    if (!res.error) { await plans.reload(); setPlanId(res.data as string); }
    return res;
  });
  const validate = async () => {
    const { data, error } = await supabase.rpc("bigi_validate_staff_plan", { p_plan_id: planId });
    if (error) return setError(errorMessage(error));
    setIssues(data as ValidationIssue[]);
  };
  const removeShift = (id: string) => act(() => supabase.from("employee_shifts").delete().eq("id", id), () => { void detail.reload(); void plans.reload(); });
  const setTarget = (employee: string, hours: string) => act(
    () => supabase.from("weekly_staff_plan_targets").upsert({ plan_id: planId, employee_id: employee, target_hours: hours === "" ? null : Number(hours) }, { onConflict: "plan_id,employee_id" }),
    () => void detail.reload());

  const employees = people.data?.employees ?? [];
  const shifts = detail.data?.shifts ?? [];
  const names = new Map(employees.map((e) => [e.id, `${e.first_name} ${e.last_name}`]));

  return (
    <>
      <PageHeader title="Schichtplaner" subtitle={`Woche ${formatDay(week, { day: "2-digit", month: "long" })} – ${formatDay(addDays(week, 6), { day: "2-digit", month: "long", year: "numeric" })}`}
        actions={<>
          {locations && <LocationSelect locations={locations} value={location} onChange={setLocation} />}
          <button className="btn-ghost" onClick={() => setWeek(addDays(week, -7))} aria-label="Vorherige Woche">‹</button>
          <input type="date" className="input w-auto" value={week} onChange={(e) => e.target.value && setWeek(mondayOf(e.target.value))} aria-label="Woche" />
          <button className="btn-ghost" onClick={() => setWeek(addDays(week, 7))} aria-label="Nächste Woche">›</button>
        </>} />

      {error && <div className="mb-4"><Notice>{error}</Notice></div>}

      <div className="mb-4 flex flex-wrap items-center gap-2">
        {plans.data?.length ? (
          <select className="input w-auto" value={planId} onChange={(e) => { setPlanId(e.target.value); setIssues(null); }} aria-label="Planversion">
            {plans.data.map((p) => <option key={p.id} value={p.id}>v{p.version} · {PLAN_STATUS[p.status]}{p.location_id ? "" : " · beide Standorte"}</option>)}
          </select>
        ) : <span className="text-sm text-muted">Kein Plan für diese Woche.</span>}
        {!plans.data?.some((p) => p.status !== "archived") && <button className="btn-primary" onClick={() => void createPlan()}>Plan anlegen</button>}
        {plan && <>
          <button className="btn-ghost" onClick={() => void validate()}>Prüfen</button>
          {["draft", "proposed"].includes(plan.status) && <button className="btn-primary" onClick={() => void setStatus("approved")}>Freigeben</button>}
          {plan.status === "approved" && <button className="btn-primary" onClick={() => void setStatus("published")}>Für Mitarbeitende veröffentlichen</button>}
          {["approved", "published"].includes(plan.status) && <button className="btn-ghost" onClick={() => void newVersion()}>Neue Version</button>}
        </>}
      </div>

      {issues && (
        <section className="card mb-4">
          <h2 className="h2 mb-2">Prüfung des Plans</h2>
          {!issues.length ? <Notice kind="ok">Keine Probleme: Der Plan kann freigegeben werden.</Notice> : (
            <ul className="space-y-1 text-sm">
              {issues.map((i, k) => (
                <li key={k} className="flex gap-2">
                  <span className={`chip ${i.severity === "error" ? "border-danger text-danger" : i.severity === "warning" ? "border-copper text-copper" : "border-line text-muted"}`}>
                    {i.severity === "error" ? "Fehler" : i.severity === "warning" ? "Warnung" : "Info"}
                  </span>
                  <span>{i.employee_id && <b>{names.get(i.employee_id) ?? "Mitarbeiter"}</b>} {i.work_date && `· ${formatDay(i.work_date)}`} — {i.message}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      )}

      {plan && (
        <section className="card overflow-x-auto p-0">
          {people.loading || detail.loading ? <Spinner /> : !employees.length ? <Empty>Diesem Standort sind keine Mitarbeitenden zugeordnet.</Empty> : (
            <table className="table min-w-[56rem]">
              <thead>
                <tr>
                  <th className="sticky left-0 bg-surface">Mitarbeiter</th>
                  {days.map((d) => <th key={d} className="text-center">{formatDay(d)}</th>)}
                  <th className="text-right">Stunden</th>
                </tr>
              </thead>
              <tbody>
                {employees.map((e) => {
                  const mine = shifts.filter((s) => s.employee_id === e.id);
                  const total = mine.reduce((s, x) => s + x.net_minutes, 0);
                  const target = detail.data?.targets.get(e.id) ?? people.data?.contracts.get(e.id);
                  const diff = target !== undefined ? total / 60 - target : null;
                  return (
                    <tr key={e.id}>
                      <td className="sticky left-0 bg-surface font-medium">{e.first_name} {e.last_name}<div className="text-xs text-muted">{e.role_title}</div></td>
                      {days.map((d) => (
                        <td key={d} className="text-center">
                          <div className="flex flex-col items-center gap-1">
                            {mine.filter((s) => s.work_date === d).map((s) => (
                              <span key={s.id} className="chip border-gold/60 text-ink">
                                {romeTime(s.starts_at)}–{romeTime(s.ends_at)}
                                {editable && <button className="text-danger" onClick={() => void removeShift(s.id)} aria-label="Schicht entfernen">×</button>}
                              </span>
                            ))}
                            {editable && <button className="text-xs text-muted hover:text-gold" onClick={() => setAdding({ employee: e.id, date: d })}>+ Schicht</button>}
                          </div>
                        </td>
                      ))}
                      <td className="text-right tabular-nums">
                        {minutesToHours(total)}
                        <div className="text-xs text-muted">
                          {editable ? (
                            <input className="w-14 rounded border border-line bg-bg px-1 text-right" type="number" min={0} max={80} step={0.5}
                              defaultValue={detail.data?.targets.get(e.id) ?? ""} placeholder={String(people.data?.contracts.get(e.id) ?? "—")}
                              onBlur={(ev) => void setTarget(e.id, ev.target.value)} aria-label="Sollstunden" />
                          ) : target ?? "—"}
                          {diff !== null && Math.abs(diff) >= 0.25 && <span className={diff > 0 ? "ml-1 text-danger" : "ml-1 text-copper"}>{diff > 0 ? "+" : ""}{diff.toFixed(1)}</span>}
                        </div>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </section>
      )}

      {adding && plan && (
        <ShiftForm planId={plan.id} location={location} employee={adding.employee} date={adding.date} employeeName={names.get(adding.employee) ?? ""}
          onClose={(saved) => { setAdding(null); if (saved) { void detail.reload(); void plans.reload(); } }} />
      )}
    </>
  );
}

function ShiftForm({ planId, location, employee, employeeName, date, onClose }: {
  planId: string; location: string; employee: string; employeeName: string; date: string; onClose: (saved: boolean) => void;
}) {
  const [f, setF] = useState({ start: "10:00", end: "18:00", role: "", breakStart: "", breakEnd: "" });
  const [error, setError] = useState<string | null>(null);

  async function submit(e: FormEvent) {
    e.preventDefault();
    const { startsAt, endsAt } = shiftRange(date, f.start, f.end);
    const { data, error } = await supabase.from("employee_shifts").insert({
      plan_id: planId, employee_id: employee, location_id: location, work_date: date, starts_at: startsAt, ends_at: endsAt, role: f.role || null,
    }).select("id").single();
    if (error) return setError(errorMessage(error));
    if (f.breakStart && f.breakEnd) {
      const b = shiftRange(f.breakStart < f.start ? addDays(date, 1) : date, f.breakStart, f.breakEnd);
      const { error: e2 } = await supabase.from("employee_shift_breaks").insert({ shift_id: data.id, starts_at: b.startsAt, ends_at: b.endsAt });
      if (e2) return setError(`Schicht gespeichert, Pause ungültig: ${errorMessage(e2)}`);
    }
    onClose(true);
  }

  return (
    <div className="fixed inset-0 z-30 flex items-end justify-center bg-black/50 p-4 sm:items-center" role="dialog" aria-modal="true">
      <form onSubmit={submit} className="card w-full max-w-md space-y-3">
        <h2 className="h2">Schicht · {employeeName}</h2>
        <p className="text-sm text-muted">{formatDay(date, { dateStyle: "full" })}. Liegt das Ende vor dem Beginn, endet die Schicht am Folgetag.</p>
        <div className="grid grid-cols-2 gap-3">
          <div><label className="label">Beginn</label><input className="input" type="time" required value={f.start} onChange={(e) => setF({ ...f, start: e.target.value })} /></div>
          <div><label className="label">Ende</label><input className="input" type="time" required value={f.end} onChange={(e) => setF({ ...f, end: e.target.value })} /></div>
          <div><label className="label">Pausenbeginn</label><input className="input" type="time" value={f.breakStart} onChange={(e) => setF({ ...f, breakStart: e.target.value })} /></div>
          <div><label className="label">Pausenende</label><input className="input" type="time" value={f.breakEnd} onChange={(e) => setF({ ...f, breakEnd: e.target.value })} /></div>
        </div>
        <div><label className="label">Einsatzbereich</label><input className="input" placeholder="Service, Bar, Küche…" value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })} /></div>
        {error && <Notice>{error}</Notice>}
        <div className="flex gap-2"><button className="btn-primary">Speichern</button><button type="button" className="btn-ghost" onClick={() => onClose(false)}>Abbrechen</button></div>
      </form>
    </div>
  );
}

function MyShifts() {
  const from = mondayOf(romeDate());
  const shifts = useAsync(async () => unwrap(await supabase.rpc("bigi_my_shifts", { p_from: from, p_to: addDays(from, 27) })) as
    { shift_id: string; work_date: string; starts_at: string; ends_at: string; role: string | null; net_minutes: number }[], [from]);
  return (
    <>
      <PageHeader title="Meine Schichten" subtitle="Nur von der Geschäftsleitung veröffentlichte Schichten" />
      <section className="card">
        {shifts.loading ? <Spinner /> : shifts.error ? <Notice>{shifts.error}</Notice> : !shifts.data?.length ? <Empty>Keine veröffentlichten Schichten.</Empty> : (
          <ul className="divide-y divide-line">
            {shifts.data.map((s) => (
              <li key={s.shift_id} className="flex justify-between py-2 text-sm">
                <span className="font-medium">{formatDay(s.work_date, { weekday: "long", day: "2-digit", month: "long" })}</span>
                <span className="tabular-nums">{romeTime(s.starts_at)}–{romeTime(s.ends_at)} · {minutesToHours(s.net_minutes)}{s.role ? ` · ${s.role}` : ""}</span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}
