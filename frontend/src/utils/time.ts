// Alle betrieblichen Datums- und Zeitangaben sind Europe/Rome (Blueprint §5.3).
export const TZ = "Europe/Rome";

const partsFmt = new Intl.DateTimeFormat("en-GB", {
  timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit",
  hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
});

function romeParts(ts: number) {
  const p = Object.fromEntries(partsFmt.formatToParts(new Date(ts)).map((x) => [x.type, x.value]));
  return { y: +p.year, m: +p.month, d: +p.day, h: +p.hour, mi: +p.minute, s: +p.second };
}

/** Abweichung von Europe/Rome zu UTC zum Zeitpunkt ts in Minuten (+60 Winter, +120 Sommer). */
export function romeOffsetMinutes(ts: number): number {
  const p = romeParts(ts);
  return Math.round((Date.UTC(p.y, p.m - 1, p.d, p.h, p.mi, p.s) - Math.floor(ts / 1000) * 1000) / 60000);
}

const pad = (n: number) => String(n).padStart(2, "0");

/** "2026-12-03" + "20:30" (Ortszeit Rom) → "2026-12-03T20:30:00+01:00". */
export function romeToIso(date: string, time: string): string {
  const [y, m, d] = date.split("-").map(Number);
  const [h, mi] = time.split(":").map(Number);
  const wall = Date.UTC(y, m - 1, d, h, mi);
  let offset = romeOffsetMinutes(wall - romeOffsetMinutes(wall) * 60000);
  // zweiter Durchlauf für Sommerzeitwechsel
  offset = romeOffsetMinutes(wall - offset * 60000);
  const sign = offset >= 0 ? "+" : "-";
  const abs = Math.abs(offset);
  return `${date}T${pad(h)}:${pad(mi)}:00${sign}${pad(Math.floor(abs / 60))}:${pad(abs % 60)}`;
}

/** Kalenderdatum in Rom für einen Zeitpunkt. */
export function romeDate(input: Date | string | number = new Date()): string {
  const p = romeParts(new Date(input).getTime());
  return `${p.y}-${pad(p.m)}-${pad(p.d)}`;
}

export function romeTime(input: Date | string | number): string {
  const p = romeParts(new Date(input).getTime());
  return `${pad(p.h)}:${pad(p.mi)}`;
}

export function addDays(date: string, days: number): string {
  const [y, m, d] = date.split("-").map(Number);
  const t = new Date(Date.UTC(y, m - 1, d + days));
  return `${t.getUTCFullYear()}-${pad(t.getUTCMonth() + 1)}-${pad(t.getUTCDate())}`;
}

/** ISO-Wochentag 1 = Montag … 7 = Sonntag eines Kalenderdatums. */
export function isoWeekday(date: string): number {
  const [y, m, d] = date.split("-").map(Number);
  return ((new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7) + 1;
}

export function mondayOf(date: string): string {
  return addDays(date, 1 - isoWeekday(date));
}

export function formatDay(date: string, opts: Intl.DateTimeFormatOptions = { weekday: "short", day: "2-digit", month: "2-digit" }) {
  const [y, m, d] = date.split("-").map(Number);
  return new Intl.DateTimeFormat("de-DE", { ...opts, timeZone: "UTC" }).format(new Date(Date.UTC(y, m - 1, d)));
}

export function formatDateTime(iso: string) {
  return new Intl.DateTimeFormat("de-DE", { timeZone: TZ, dateStyle: "short", timeStyle: "short" }).format(new Date(iso));
}

export function minutesToHours(min: number): string {
  return `${Math.floor(min / 60)}:${pad(min % 60)} h`;
}
