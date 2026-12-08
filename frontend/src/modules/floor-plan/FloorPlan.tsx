import { useEffect, useMemo, useRef, useState } from "react";
import { LocationSelect, Notice, PageHeader, Spinner } from "@/components/ui";
import { unwrap, useAsync } from "@/hooks/useAsync";
import { useLocations } from "@/hooks/useLocations";
import { useAccess } from "@/security/AccessContext";
import { errorMessage, supabase } from "@/services/supabase";
import type { FloorElement, FloorVersion, RestaurantTable, TableShape, TableStatus } from "@/types/domain";
import { romeDate, romeTime, romeToIso } from "@/utils/time";

// Statusfarben + Textbezeichnungen (nie nur Farbe, Blueprint §20.3).
const STATE: Record<TableStatus["state"], { label: string; fill: string; stroke: string }> = {
  free:        { label: "Frei",             fill: "rgb(var(--ok) / 0.18)",     stroke: "rgb(var(--ok))" },
  occupied:    { label: "Besetzt",          fill: "rgb(var(--danger) / 0.20)", stroke: "rgb(var(--danger))" },
  reserved:    { label: "Reserviert",       fill: "rgb(var(--info) / 0.20)",   stroke: "rgb(var(--info))" },
  vip:         { label: "VIP",             fill: "rgb(var(--gold) / 0.28)",   stroke: "rgb(var(--gold))" },
  unavailable: { label: "Nicht verfügbar",  fill: "rgb(var(--muted) / 0.15)",  stroke: "rgb(var(--muted))" },
};
const SHAPES: { value: TableShape; label: string }[] = [
  { value: "square", label: "Quadratisch" }, { value: "rectangle", label: "Rechteckig" }, { value: "round", label: "Rund" },
  { value: "oval", label: "Oval" }, { value: "high", label: "Stehtisch" }, { value: "long", label: "Langer Tisch" },
];
const snap = (n: number) => Math.round(n / 5) * 5;

interface Area { id: string; name: string; kind: string }

export function FloorPlan() {
  const { can } = useAccess();
  const { data: locations } = useLocations();
  const [location, setLocation] = useState("");
  const [versionId, setVersionId] = useState("");
  const [editing, setEditing] = useState(false);
  const [at, setAt] = useState({ date: romeDate(), time: romeTime(new Date()) });
  const [elements, setElements] = useState<FloorElement[]>([]);
  const [dirty, setDirty] = useState<Set<string>>(new Set());
  const [selected, setSelected] = useState<string | null>(null);
  const [message, setMessage] = useState<{ kind: "error" | "ok"; text: string } | null>(null);
  useEffect(() => { if (!location && locations?.length) setLocation(locations[0].id); }, [locations, location]);
  const canEdit = !!location && can("floor_plan.edit", location);

  const versions = useAsync(async () => {
    if (!location) return [];
    return unwrap(await supabase.from("floor_plan_versions").select("*").eq("location_id", location).order("created_at")) as FloorVersion[];
  }, [location]);
  useEffect(() => {
    const active = versions.data?.find((v) => v.is_active) ?? versions.data?.[0];
    setVersionId(active?.id ?? "");
  }, [versions.data]);
  const version = versions.data?.find((v) => v.id === versionId);

  const plan = useAsync(async () => {
    if (!versionId) return null;
    const [els, tables, areas] = await Promise.all([
      supabase.from("floor_plan_elements").select("*").eq("version_id", versionId).order("z_index"),
      supabase.from("restaurant_tables").select("*").eq("location_id", location),
      supabase.from("restaurant_areas").select("id, name, kind").eq("location_id", location).eq("active", true).order("sort_order"),
    ]);
    return { elements: unwrap(els) as FloorElement[], tables: unwrap(tables) as RestaurantTable[], areas: unwrap(areas) as Area[] };
  }, [versionId, location]);
  useEffect(() => { setElements(plan.data?.elements.map((e) => ({ ...e, x: +e.x, y: +e.y, width: +e.width, height: +e.height, rotation: +e.rotation })) ?? []); setDirty(new Set()); setSelected(null); }, [plan.data]);

  const status = useAsync(async () => {
    if (!location || editing) return [];
    return unwrap(await supabase.rpc("bigi_floor_status", { p_location: location, p_at: romeToIso(at.date, at.time) })) as TableStatus[];
  }, [location, at, editing]);

  const tablesById = useMemo(() => new Map((plan.data?.tables ?? []).map((t) => [t.id, t])), [plan.data]);
  const statusById = useMemo(() => new Map((status.data ?? []).map((s) => [s.table_id, s])), [status.data]);

  // --- Ziehen (Pointer-Events: Maus, Stift und Finger) ---
  const svg = useRef<SVGSVGElement>(null);
  const drag = useRef<{ id: string; dx: number; dy: number } | null>(null);
  const toSvg = (e: React.PointerEvent) => {
    const pt = svg.current!.createSVGPoint();
    pt.x = e.clientX; pt.y = e.clientY;
    return pt.matrixTransform(svg.current!.getScreenCTM()!.inverse());
  };
  const update = (id: string, patch: Partial<FloorElement>) => {
    setElements((els) => els.map((e) => (e.id === id ? { ...e, ...patch } : e)));
    setDirty((d) => new Set(d).add(id));
  };
  function onPointerDown(e: React.PointerEvent, el: FloorElement) {
    setSelected(el.id);
    if (!editing) return;
    (e.target as Element).setPointerCapture(e.pointerId);
    const p = toSvg(e);
    drag.current = { id: el.id, dx: p.x - el.x, dy: p.y - el.y };
  }
  function onPointerMove(e: React.PointerEvent) {
    if (!drag.current || !version) return;
    const p = toSvg(e);
    const el = elements.find((x) => x.id === drag.current!.id)!;
    update(el.id, {
      x: Math.max(0, Math.min(version.canvas_width - el.width, snap(p.x - drag.current.dx))),
      y: Math.max(0, Math.min(version.canvas_height - el.height, snap(p.y - drag.current.dy))),
    });
  }

  async function save() {
    const changed = elements.filter((e) => dirty.has(e.id));
    for (const e of changed) {
      const { error } = await supabase.from("floor_plan_elements")
        .update({ x: e.x, y: e.y, width: e.width, height: e.height, rotation: e.rotation, label: e.label }).eq("id", e.id);
      if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    }
    setDirty(new Set());
    setMessage({ kind: "ok", text: `${changed.length} Elemente gespeichert` });
  }

  async function updateTable(id: string, patch: Partial<RestaurantTable>) {
    const { error } = await supabase.from("restaurant_tables").update(patch).eq("id", id);
    if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    void plan.reload();
  }

  async function addTable(areaId: string) {
    const code = prompt("Code des neuen Tisches (z. B. E13, Garten 8)")?.trim();
    if (!code || !version) return;
    const { data, error } = await supabase.from("restaurant_tables")
      .insert({ location_id: location, area_id: areaId, code, display_number: code.replace(/\D+/g, "") || null, seats: 4 }).select("id").single();
    if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    const { error: e2 } = await supabase.from("floor_plan_elements").insert({
      version_id: version.id, element_type: "table", table_id: data.id, area_id: areaId, label: code,
      x: version.canvas_width / 2 - 35, y: version.canvas_height / 2 - 35, width: 70, height: 70,
    });
    if (e2) setMessage({ kind: "error", text: errorMessage(e2) });
    void plan.reload();
  }

  async function removeTable(el: FloorElement) {
    if (!el.table_id || !confirm("Tisch deaktivieren? Die Gäste- und Reservierungshistorie bleibt erhalten.")) return;
    const { error } = await supabase.from("restaurant_tables").update({ active: false }).eq("id", el.table_id);
    if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    await supabase.from("floor_plan_elements").delete().eq("id", el.id);
    void plan.reload();
  }

  async function cloneVersion() {
    const name = prompt("Name der neuen Konfiguration (z. B. Sommer 2027)")?.trim();
    if (!name) return;
    const { data, error } = await supabase.rpc("bigi_clone_floor_plan", { p_version_id: versionId, p_name: name, p_season: null });
    if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    await versions.reload();
    setVersionId(data as string);
  }

  async function activateVersion() {
    const { error } = await supabase.rpc("bigi_activate_floor_plan", { p_version_id: versionId });
    if (error) return setMessage({ kind: "error", text: errorMessage(error) });
    void versions.reload();
  }

  const sel = elements.find((e) => e.id === selected);
  const selTable = sel?.table_id ? tablesById.get(sel.table_id) : undefined;
  const selStatus = sel?.table_id ? statusById.get(sel.table_id) : undefined;

  return (
    <>
      <PageHeader title="Tischpläne" subtitle={version ? `${version.name}${version.is_active ? " · aktiv" : " · nicht aktiv"}` : undefined}
        actions={<>
          {locations && <LocationSelect locations={locations} value={location} onChange={(id) => { setLocation(id); setEditing(false); }} />}
          {versions.data && versions.data.length > 1 && (
            <select className="input w-auto" value={versionId} onChange={(e) => setVersionId(e.target.value)} aria-label="Konfiguration">
              {versions.data.map((v) => <option key={v.id} value={v.id}>{v.name}{v.is_active ? " (aktiv)" : ""}</option>)}
            </select>
          )}
          {canEdit && <button className={editing ? "btn-primary" : "btn-ghost"} onClick={() => setEditing((e) => !e)}>{editing ? "Bearbeitung beenden" : "Bearbeiten"}</button>}
        </>} />

      {message && <div className="mb-4"><Notice kind={message.kind}>{message.text}</Notice></div>}

      {!editing && (
        <div className="mb-3 flex flex-wrap items-center gap-3 text-xs">
          <input type="date" className="input w-auto" value={at.date} onChange={(e) => setAt((a) => ({ ...a, date: e.target.value }))} aria-label="Datum" />
          <input type="time" className="input w-auto" value={at.time} onChange={(e) => setAt((a) => ({ ...a, time: e.target.value }))} aria-label="Uhrzeit" />
          {Object.entries(STATE).map(([k, s]) => (
            <span key={k} className="chip" style={{ borderColor: s.stroke, color: s.stroke }}>{s.label}</span>
          ))}
        </div>
      )}

      {editing && (
        <div className="mb-3 flex flex-wrap gap-2">
          <button className="btn-primary" disabled={!dirty.size} onClick={() => void save()}>Positionen speichern ({dirty.size})</button>
          {plan.data?.areas.map((a) => <button key={a.id} className="btn-ghost" onClick={() => void addTable(a.id)}>+ Tisch in {a.name}</button>)}
          <button className="btn-ghost" onClick={() => void cloneVersion()}>Konfiguration duplizieren</button>
          {version && !version.is_active && <button className="btn-ghost" onClick={() => void activateVersion()}>Diese Konfiguration aktivieren</button>}
        </div>
      )}

      <div className="grid gap-4 lg:grid-cols-[1fr_18rem]">
        <div className="card overflow-hidden p-2">
          {plan.loading || !version ? <Spinner /> : plan.error ? <Notice>{plan.error}</Notice> : (
            <svg ref={svg} viewBox={`0 0 ${version.canvas_width} ${version.canvas_height}`} className="h-auto w-full touch-none select-none"
              role="img" aria-label={`Tischplan ${version.name}`} onPointerMove={onPointerMove} onPointerUp={() => (drag.current = null)}>
              <rect width={version.canvas_width} height={version.canvas_height} fill="rgb(var(--bg))" />
              {editing && <pattern id="grid" width="25" height="25" patternUnits="userSpaceOnUse"><path d="M25 0H0V25" fill="none" stroke="rgb(var(--line))" strokeWidth="0.5" /></pattern>}
              {editing && <rect width={version.canvas_width} height={version.canvas_height} fill="url(#grid)" />}
              {elements.map((el) => {
                const cx = el.x + el.width / 2, cy = el.y + el.height / 2;
                const t = el.table_id ? tablesById.get(el.table_id) : undefined;
                const st = el.table_id ? statusById.get(el.table_id) : undefined;
                const look = st ? STATE[st.state] : { fill: "rgb(var(--raised))", stroke: "rgb(var(--gold))", label: "" };
                const isSel = el.id === selected;
                return (
                  <g key={el.id} transform={`rotate(${el.rotation} ${cx} ${cy})`} onPointerDown={(e) => onPointerDown(e, el)}
                     className={editing || el.element_type === "table" ? "cursor-pointer" : ""}>
                    {el.element_type === "table" ? (
                      <>
                        {t?.shape === "round" || t?.shape === "oval"
                          ? <ellipse cx={cx} cy={cy} rx={el.width / 2} ry={el.height / 2} fill={look.fill} stroke={isSel ? "rgb(var(--copper))" : look.stroke} strokeWidth={isSel ? 3 : 1.5} />
                          : <rect x={el.x} y={el.y} width={el.width} height={el.height} rx={t?.shape === "high" ? 14 : 6} fill={look.fill} stroke={isSel ? "rgb(var(--copper))" : look.stroke} strokeWidth={isSel ? 3 : 1.5} strokeDasharray={t?.shape === "high" ? "4 2" : undefined} />}
                        <text x={cx} y={cy - (st?.guest_name ? 4 : -4)} textAnchor="middle" fontSize="13" fontWeight="600" fill="rgb(var(--ink))">{t?.code ?? el.label}</text>
                        {st?.guest_name && <text x={cx} y={cy + 12} textAnchor="middle" fontSize="9.5" fill="rgb(var(--ink))">{st.guest_name.slice(0, 14)}</text>}
                        {!st?.guest_name && t && <text x={cx} y={cy + 20} textAnchor="middle" fontSize="9" fill="rgb(var(--muted))">{t.seats} Pl.</text>}
                      </>
                    ) : (
                      <>
                        <rect x={el.x} y={el.y} width={el.width} height={el.height} rx={3}
                          fill={el.element_type === "counter" ? "rgb(var(--copper) / 0.25)" : el.element_type === "wall" ? "rgb(var(--line))" : "transparent"}
                          stroke={el.element_type === "entrance" || el.element_type === "passage" ? "rgb(var(--muted))" : "none"} strokeDasharray="5 3" />
                        {el.label && <text x={cx} y={cy + 4} textAnchor="middle" fontSize="11" letterSpacing="2" fill="rgb(var(--muted))"
                          transform={el.height > el.width * 2 ? `rotate(-90 ${cx} ${cy})` : undefined}>{el.label}</text>}
                      </>
                    )}
                  </g>
                );
              })}
            </svg>
          )}
        </div>

        <aside className="card space-y-3 text-sm">
          {!sel ? <p className="text-muted">{editing ? "Element ziehen oder zum Bearbeiten auswählen." : "Tisch für Details auswählen."}</p> : (
            <>
              <div className="h2">{selTable?.code ?? sel.label ?? sel.element_type}</div>
              {!editing && selStatus && (
                <div>
                  <span className="chip" style={{ borderColor: STATE[selStatus.state].stroke, color: STATE[selStatus.state].stroke }}>{STATE[selStatus.state].label}</span>
                  {selStatus.guest_name && <p className="mt-2">{selStatus.guest_name} · {selStatus.party_size} Personen · {selStatus.starts_at && romeTime(selStatus.starts_at)}</p>}
                </div>
              )}
              {editing && (
                <>
                  {selTable && (
                    <div className="grid grid-cols-2 gap-2">
                      <div className="col-span-2"><label className="label">Code</label>
                        <input className="input" defaultValue={selTable.code} onBlur={(e) => e.target.value.trim() && e.target.value !== selTable.code && void updateTable(selTable.id, { code: e.target.value.trim() })} /></div>
                      <div><label className="label">Plätze</label>
                        <input className="input" type="number" min={1} max={40} defaultValue={selTable.seats} onBlur={(e) => +e.target.value !== selTable.seats && void updateTable(selTable.id, { seats: +e.target.value })} /></div>
                      <div><label className="label">Form</label>
                        <select className="input" value={selTable.shape} onChange={(e) => void updateTable(selTable.id, { shape: e.target.value as TableShape })}>
                          {SHAPES.map((s) => <option key={s.value} value={s.value}>{s.label}</option>)}
                        </select></div>
                      <div className="col-span-2"><label className="label">Verfügbarkeit</label>
                        <select className="input" value={selTable.status} onChange={(e) => void updateTable(selTable.id, { status: e.target.value as RestaurantTable["status"] })}>
                          <option value="available">Verfügbar</option><option value="unavailable">Nicht verfügbar</option>
                        </select></div>
                    </div>
                  )}
                  <div className="grid grid-cols-3 gap-2">
                    <div><label className="label">Breite</label><input className="input" type="number" min={10} value={sel.width} onChange={(e) => update(sel.id, { width: Math.max(10, +e.target.value) })} /></div>
                    <div><label className="label">Höhe</label><input className="input" type="number" min={10} value={sel.height} onChange={(e) => update(sel.id, { height: Math.max(10, +e.target.value) })} /></div>
                    <div><label className="label">Drehung</label><input className="input" type="number" step={15} value={sel.rotation} onChange={(e) => update(sel.id, { rotation: ((+e.target.value % 360) + 360) % 360 })} /></div>
                  </div>
                  <div className="flex gap-2">
                    <button className="btn-ghost flex-1" onClick={() => update(sel.id, { rotation: (sel.rotation + 345) % 360 })}>↺ 15°</button>
                    <button className="btn-ghost flex-1" onClick={() => update(sel.id, { rotation: (sel.rotation + 15) % 360 })}>↻ 15°</button>
                  </div>
                  {sel.table_id && <button className="btn-danger w-full" onClick={() => void removeTable(sel)}>Tisch deaktivieren</button>}
                </>
              )}
            </>
          )}
        </aside>
      </div>
    </>
  );
}
