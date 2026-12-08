// BIGI Executive AI — Backend-Tools (Blueprint §27).
//
// Hier durchgesetzte Regeln:
//  * Das Modell sendet nie SQL. Jedes Tool ist eine feste Abfrage oder RPC mit geprüften Argumenten.
//  * Jede Abfrage läuft mit dem JWT des BENUTZERS → RLS entscheidet, was sichtbar ist.
//  * Schreibende Tools legen nur OFFENE Vorschläge an (bigi_propose_action); ausgeführt
//    wird erst, wenn der Benutzer in der App bestätigt (bigi_decide_action).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { int, isoDate, isoDateTime, str, uuid } from "../_shared/validation.ts";

export interface ToolContext {
  supabase: SupabaseClient;
  conversationId: string | null;
  proposals: { id: string; action_type: string; summary: string }[];
}

type Json = Record<string, unknown>;
type ToolResult = Json | Json[];

const MAX_TOOL_OUTPUT_CHARS = 30_000;

// Bestehende Analyse-Views (Blueprint §10.4, §14.3) + BIGI-Views. Nur lesend.
const VIEWS: Record<string, { view: string; description: string }> = {
  get_low_stock: { view: "stock_alerts", description: "Produkte unter dem Mindestbestand je Standort." },
  get_inventory: { view: "inventory_dashboard", description: "Bestände und Lagerwert je Standort." },
  get_inventory_by_category: { view: "inventory_by_category", description: "Lager nach Kategorie zusammengefasst." },
  prepare_supplier_order: { view: "reorder_by_supplier", description: "Nachzubestellende Produkte nach Lieferant gruppiert (nur lesend, es wird keine Bestellung gesendet)." },
  get_reorder_items: { view: "reorder_items", description: "Nachzubestellende Produkte." },
  get_reorder_blocked: { view: "reorder_blocked", description: "Gesperrte Nachbestellungen mit Begründung." },
  get_sales_summary: { view: "revenue_monthly_analytics", description: "Monatliche Erlöse je Standort." },
  get_expense_summary: { view: "expenses_monthly_analytics", description: "Monatliche Ausgaben nach Kategorie und Standort." },
  get_profitability: { view: "monthly_profitability", description: "Monatliche Rentabilität je Standort." },
  get_income_statement: { view: "monthly_income_statement", description: "Monatliche betriebliche Erfolgsrechnung je Standort." },
  get_company_income_statement: { view: "company_monthly_income_statement", description: "Monatliche konsolidierte betriebliche Erfolgsrechnung der BIGI SRL." },
  get_cost_structure: { view: "monthly_cost_structure", description: "Monatliche Kostenstruktur (Anteile)." },
  get_expiring_batches: { view: "bigi_expiring_batches", description: "Chargen, die in den nächsten 7 Tagen ablaufen." },
};

const fn = (name: string, description: string, properties: Json, required: string[] = []) => ({
  type: "function",
  name,
  description,
  parameters: { type: "object", properties, required, additionalProperties: false },
});

export const TOOL_DEFINITIONS = [
  ...Object.entries(VIEWS).map(([name, v]) =>
    fn(name, `${v.description} Quelle: View ${v.view}. Liefert höchstens 'limit' Zeilen.`, {
      limit: { type: "integer", minimum: 1, maximum: 200, description: "Maximale Zeilenzahl (Standard 100)" },
    })
  ),
  fn("find_customer", "Sucht Gäste nach Vor- und/oder Nachname. Liefert Vorlieben (mit Quelle: explicit/observed/ai_suggestion), Lieblingstische und VIP-Stufe. Bei mehreren Treffern den Benutzer fragen, wer gemeint ist.", {
    query: { type: "string", description: "Vorname, Nachname oder beides" },
  }, ["query"]),
  fn("check_table_availability", "Freie Tische eines Standorts in einem Zeitfenster, mit Kennzeichnung der Lieblingstische des Gastes, falls angegeben.", {
    location_id: { type: "string" },
    starts_at: { type: "string", description: "ISO 8601 mit Offset, z. B. 2026-12-03T20:30:00+01:00" },
    duration_minutes: { type: "integer", minimum: 15, maximum: 720 },
    party_size: { type: "integer", minimum: 1, maximum: 200 },
    customer_id: { type: "string" },
  }, ["location_id", "starts_at", "party_size"]),
  fn("get_reservations", "Reservierungen eines Standorts für ein Datum (Zeitzone Europe/Rome).", {
    location_id: { type: "string" },
    date: { type: "string", description: "YYYY-MM-DD" },
  }, ["location_id", "date"]),
  fn("propose_reservation", "Bereitet eine Reservierung vor, die der Benutzer BESTÄTIGEN muss. Speichert sie nicht. Vorher die Verfügbarkeit prüfen.", {
    location_id: { type: "string" },
    guest_name: { type: "string" },
    customer_id: { type: "string" },
    party_size: { type: "integer", minimum: 1, maximum: 200 },
    starts_at: { type: "string", description: "ISO 8601 mit Offset" },
    duration_minutes: { type: "integer", minimum: 15, maximum: 720 },
    table_codes: { type: "array", items: { type: "string" }, minItems: 1, maxItems: 8 },
    special_requests: { type: "string" },
  }, ["location_id", "guest_name", "party_size", "starts_at", "table_codes"]),
  fn("propose_customer_table_preference", "Bereitet das Speichern eines AUSDRÜCKLICH genannten Lieblingstisches vor, zu bestätigen.", {
    customer_id: { type: "string" },
    location_id: { type: "string" },
    table_code: { type: "string", description: "z. B. 'Garten 4', 'S7', 'I3'" },
    condition: { type: "string", enum: ["any", "rain", "sun", "summer", "winter", "evening", "lunch"] },
    rank: { type: "integer", minimum: 1, maximum: 10 },
  }, ["customer_id", "location_id", "table_code"]),
  fn("propose_customer_preference", "Bereitet das Speichern einer Gästevorliebe vor, zu bestätigen. source=explicit nur, wenn der Gast sie geäußert hat; observed für beobachtete Gewohnheiten.", {
    customer_id: { type: "string" },
    category: { type: "string", enum: ["area", "dish", "drink", "seating", "service", "dietary", "other"] },
    value: { type: "string" },
    condition: { type: "string" },
    source: { type: "string", enum: ["explicit", "observed"] },
  }, ["customer_id", "category", "value", "source"]),
  fn("get_staff_overview", "Aktives Personal mit Standorten, Verträgen, Verfügbarkeiten, Abwesenheiten und bestehenden Plänen der Woche.", {
    week_start: { type: "string", description: "Montag der Woche, YYYY-MM-DD" },
  }, ["week_start"]),
  fn("propose_staff_plan", "Bereitet einen Wochenplan zur FREIGABE vor. Nach der Bestätigung wird er als 'vorgeschlagen' gespeichert und von der deterministischen Prüfung kontrolliert.", {
    location_id: { type: "string", description: "Standort des Plans (weglassen für einen gemeinsamen Plan beider Standorte)" },
    week_start: { type: "string", description: "Montag, YYYY-MM-DD" },
    notes: { type: "string" },
    targets: {
      type: "array", maxItems: 60,
      items: {
        type: "object", additionalProperties: false,
        properties: {
          employee_id: { type: "string" },
          target_hours: { type: "number", minimum: 0, maximum: 80 },
          rest_dates: { type: "array", items: { type: "string" } },
        },
        required: ["employee_id"],
      },
    },
    shifts: {
      type: "array", maxItems: 300,
      items: {
        type: "object", additionalProperties: false,
        properties: {
          employee_id: { type: "string" },
          location_id: { type: "string" },
          work_date: { type: "string" },
          starts_at: { type: "string" },
          ends_at: { type: "string" },
          role: { type: "string" },
          breaks: {
            type: "array", maxItems: 3,
            items: { type: "object", additionalProperties: false, properties: { starts_at: { type: "string" }, ends_at: { type: "string" } }, required: ["starts_at", "ends_at"] },
          },
        },
        required: ["employee_id", "location_id", "work_date", "starts_at", "ends_at"],
      },
    },
  }, ["week_start", "shifts"]),
  fn("validate_staff_plan", "Führt die deterministische Prüfung für einen gespeicherten Plan aus (Überschneidungen, Stunden, Ruhezeiten, Abwesenheiten).", {
    plan_id: { type: "string" },
  }, ["plan_id"]),
];

class ToolError extends Error {}

function need<T>(value: T | null, field: string): T {
  if (value === null) throw new ToolError(`Ungültiger Parameter: ${field}`);
  return value;
}

async function propose(ctx: ToolContext, actionType: string, summary: string, payload: Json, locationId: string | null) {
  const { data, error } = await ctx.supabase.rpc("bigi_propose_action", {
    p_action_type: actionType,
    p_summary: summary,
    p_payload: payload,
    p_location_id: locationId,
    p_conversation_id: ctx.conversationId,
  });
  if (error) throw new ToolError(error.message);
  ctx.proposals.push({ id: data as string, action_type: actionType, summary });
  return { proposal_id: data, status: "wartet_auf_bestaetigung", summary };
}

async function tableIdsByCode(ctx: ToolContext, locationId: string, codes: string[]) {
  const { data, error } = await ctx.supabase
    .from("restaurant_tables")
    .select("id, code, seats")
    .eq("location_id", locationId)
    .eq("active", true);
  if (error) throw new ToolError(error.message);
  const byCode = new Map((data ?? []).map((t) => [String(t.code).toLowerCase(), t]));
  const found = codes.map((c) => byCode.get(c.trim().toLowerCase()));
  const missing = codes.filter((_, i) => !found[i]);
  if (missing.length) throw new ToolError(`Tische nicht gefunden: ${missing.join(", ")}`);
  return found as { id: string; code: string; seats: number }[];
}

async function run(name: string, args: Json, ctx: ToolContext): Promise<ToolResult> {
  const sb = ctx.supabase;

  if (name in VIEWS) {
    const limit = int(args.limit ?? 100, 1, 200) ?? 100;
    const { data, error } = await sb.from(VIEWS[name].view).select("*").limit(limit);
    if (error) throw new ToolError(`View ${VIEWS[name].view} nicht verfügbar: ${error.message}`);
    return { source: VIEWS[name].view, rows: data ?? [], row_count: data?.length ?? 0, limit };
  }

  switch (name) {
    case "find_customer": {
      // nur Buchstaben, Leerzeichen, Apostrophe und Bindestriche: sicher innerhalb eines PostgREST-or()-Filters
      const q = need(str(args.query, 80), "query").replace(/[^\p{L}\s'-]/gu, " ");
      const terms = q.split(/\s+/).filter(Boolean).slice(0, 3);
      let query = sb.from("customers")
        .select("id, first_name, last_name, preferred_location_id, operational_notes, customer_preferences(category, value, condition, source, confirmed_at), customer_table_preferences(condition, rank, source, restaurant_tables(code, location_id)), customer_vip_status(level, source, valid_to)")
        .eq("active", true)
        .limit(10);
      for (const t of terms) query = query.or(`first_name.ilike.%${t}%,last_name.ilike.%${t}%`);
      const { data, error } = await query;
      if (error) throw new ToolError(error.message);
      return { matches: data ?? [], count: data?.length ?? 0 };
    }

    case "check_table_availability": {
      const location = need(uuid(args.location_id), "location_id");
      const startsAt = need(isoDateTime(args.starts_at), "starts_at");
      const minutes = int(args.duration_minutes ?? 120, 15, 720) ?? 120;
      const party = need(int(args.party_size, 1, 200), "party_size");
      const endsAt = new Date(Date.parse(startsAt) + minutes * 60_000).toISOString();
      const { data, error } = await sb.rpc("bigi_find_available_tables", {
        p_location: location, p_starts_at: startsAt, p_ends_at: endsAt, p_party_size: party,
      });
      if (error) throw new ToolError(error.message);
      let preferred: string[] = [];
      const customer = uuid(args.customer_id);
      if (customer) {
        const { data: prefs } = await sb.from("customer_table_preferences")
          .select("table_id, condition, rank").eq("customer_id", customer).eq("active", true).order("rank");
        preferred = (prefs ?? []).map((p) => p.table_id);
      }
      return {
        window: { starts_at: startsAt, ends_at: endsAt },
        party_size: party,
        available: (data ?? []).map((t: Json) => ({ ...t, customer_preferred: preferred.includes(t.table_id as string) })),
      };
    }

    case "get_reservations": {
      const location = need(uuid(args.location_id), "location_id");
      const date = need(isoDate(args.date), "date");
      // der Tag in Europe/Rome; ein ±1-Tag-Fenster mit DB-seitiger Filterung wäre hier übertrieben,
      // daher ein großzügiges UTC-Fenster; das Modell liest starts_at mit seinem Offset.
      const from = new Date(Date.parse(date + "T00:00:00Z") - 2 * 3600_000).toISOString();
      const to = new Date(Date.parse(date + "T00:00:00Z") + 26 * 3600_000).toISOString();
      const { data, error } = await sb.from("reservations")
        .select("id, guest_name, party_size, starts_at, ends_at, status, special_requests, customer_id, reservation_tables(restaurant_tables(code))")
        .eq("location_id", location).gte("starts_at", from).lt("starts_at", to).order("starts_at");
      if (error) throw new ToolError(error.message);
      return { date, timezone: "Europe/Rome", reservations: data ?? [] };
    }

    case "propose_reservation": {
      const location = need(uuid(args.location_id), "location_id");
      const guest = need(str(args.guest_name, 120), "guest_name");
      const party = need(int(args.party_size, 1, 200), "party_size");
      const startsAt = need(isoDateTime(args.starts_at), "starts_at");
      const codes = Array.isArray(args.table_codes) ? args.table_codes.filter((c): c is string => typeof c === "string").slice(0, 8) : [];
      if (!codes.length) throw new ToolError("Mindestens einen Tisch angeben (vorher die Verfügbarkeit prüfen)");
      const tables = await tableIdsByCode(ctx, location, codes);
      const seats = tables.reduce((s, t) => s + t.seats, 0);
      if (seats < party) throw new ToolError(`Zu wenig Plätze: ${seats} Plätze für ${party} Personen`);
      const when = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Rome", dateStyle: "full", timeStyle: "short" }).format(new Date(startsAt));
      return await propose(ctx, "create_reservation",
        `Reservierung ${guest}, ${party} Personen, ${when}, Tisch${tables.length > 1 ? "e" : ""} ${tables.map((t) => t.code).join(" + ")}`,
        {
          location_id: location, guest_name: guest, customer_id: uuid(args.customer_id), party_size: party, starts_at: startsAt,
          duration_minutes: int(args.duration_minutes, 15, 720), table_ids: tables.map((t) => t.id),
          special_requests: str(args.special_requests, 500),
        }, location);
    }

    case "propose_customer_table_preference": {
      const customer = need(uuid(args.customer_id), "customer_id");
      const location = need(uuid(args.location_id), "location_id");
      const code = need(str(args.table_code, 30), "table_code");
      const condition = typeof args.condition === "string" ? args.condition : "any";
      const [table] = await tableIdsByCode(ctx, location, [code]);
      const { data: c } = await sb.from("customers").select("first_name, last_name").eq("id", customer).single();
      const who = c ? `${c.first_name} ${c.last_name ?? ""}`.trim() : "Gast";
      const cond = condition === "any" ? "" : ` (Bedingung: ${condition})`;
      return await propose(ctx, "upsert_customer_table_preference", `${who} bevorzugt Tisch ${table.code}${cond}`, {
        customer_id: customer, table_id: table.id, condition, rank: int(args.rank, 1, 10) ?? 1,
      }, location);
    }

    case "propose_customer_preference": {
      const customer = need(uuid(args.customer_id), "customer_id");
      const value = need(str(args.value, 300), "value");
      const category = need(str(args.category, 20), "category");
      const source = args.source === "observed" ? "observed" : "explicit";
      return await propose(ctx, "add_customer_preference",
        `${source === "explicit" ? "Geäußerte" : "Beobachtete"} Vorliebe (${category}): ${value}`,
        { customer_id: customer, category, value, condition: str(args.condition, 100), source }, null);
    }

    case "get_staff_overview": {
      const weekStart = need(isoDate(args.week_start), "week_start");
      const weekEnd = new Date(Date.parse(weekStart + "T00:00:00Z") + 7 * 86400_000).toISOString().slice(0, 10);
      const [employees, absences, plans] = await Promise.all([
        sb.from("employee_profiles")
          .select("id, first_name, last_name, role_title, skills, employee_locations(location_id, is_primary, active), employee_contracts(contract_type, weekly_hours, daily_hours, max_daily_hours, min_rest_hours, rest_days_per_week, valid_from, valid_to), employee_availability(weekday, on_date, start_time, end_time, kind, note)")
          .eq("active", true),
        sb.from("employee_absences").select("employee_id, kind, starts_at, ends_at, status")
          .lt("starts_at", weekEnd + "T23:59:59Z").gt("ends_at", weekStart + "T00:00:00Z"),
        sb.from("weekly_staff_plans").select("id, location_id, version, status, source").eq("week_start", weekStart),
      ]);
      for (const r of [employees, absences, plans]) if (r.error) throw new ToolError(r.error.message);
      return { week_start: weekStart, employees: employees.data, absences: absences.data, existing_plans: plans.data };
    }

    case "propose_staff_plan": {
      const weekStart = need(isoDate(args.week_start), "week_start");
      if (new Date(weekStart + "T00:00:00Z").getUTCDay() !== 1) throw new ToolError("week_start muss ein Montag sein");
      const location = args.location_id === undefined ? null : need(uuid(args.location_id), "location_id");
      const shifts = Array.isArray(args.shifts) ? args.shifts as Json[] : [];
      if (!shifts.length) throw new ToolError("Keine Schichten im Plan");
      for (const s of shifts) {
        need(uuid(s.employee_id), "shifts.employee_id");
        need(uuid(s.location_id), "shifts.location_id");
        need(isoDate(s.work_date), "shifts.work_date");
        need(isoDateTime(s.starts_at), "shifts.starts_at");
        need(isoDateTime(s.ends_at), "shifts.ends_at");
      }
      const targets = Array.isArray(args.targets) ? args.targets as Json[] : [];
      for (const t of targets) need(uuid(t.employee_id), "targets.employee_id");
      const employees = new Set(shifts.map((s) => s.employee_id)).size;
      return await propose(ctx, "staff_plan",
        `Wochenplan ab ${weekStart}: ${shifts.length} Schichten für ${employees} Mitarbeitende`,
        { location_id: location, week_start: weekStart, notes: str(args.notes, 1000), targets, shifts }, location);
    }

    case "validate_staff_plan": {
      const plan = need(uuid(args.plan_id), "plan_id");
      const { data, error } = await sb.rpc("bigi_validate_staff_plan", { p_plan_id: plan });
      if (error) throw new ToolError(error.message);
      return { plan_id: plan, issues: data ?? [] };
    }
  }
  throw new ToolError(`Unbekanntes Tool: ${name}`);
}

/** Führt einen Tool-Aufruf aus und liefert immer einen String für function_call_output. */
export async function executeTool(name: string, rawArguments: string | undefined, ctx: ToolContext): Promise<string> {
  let args: Json;
  try {
    const parsed = JSON.parse(rawArguments || "{}");
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error();
    args = parsed;
  } catch {
    return JSON.stringify({ error: "Ungültige Argumente" });
  }
  try {
    const out = JSON.stringify(await run(name, args, ctx));
    return out.length > MAX_TOOL_OUTPUT_CHARS
      ? JSON.stringify({ truncated: true, note: "Ausgabe gekürzt: 'limit' verringern", data: out.slice(0, MAX_TOOL_OUTPUT_CHARS) })
      : out;
  } catch (e) {
    return JSON.stringify({ error: e instanceof ToolError ? e.message : "Fehler im Tool" });
  }
}
