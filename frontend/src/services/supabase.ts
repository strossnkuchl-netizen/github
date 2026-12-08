import { createClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;

export const configured = Boolean(url && key);

// Nur der öffentliche Schlüssel gelangt in den Browser. Sitzungen nutzen
// kurzlebige, automatisch erneuerte JWTs; es wird kein Passwort gespeichert.
export const supabase = createClient(url ?? "http://localhost:54321", key ?? "missing", {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false },
});

/** Wandelt Supabase-/PostgREST-Fehler in eine verständliche deutsche Meldung um. */
export function errorMessage(error: unknown): string {
  if (!error) return "";
  if (typeof error === "string") return error;
  const e = error as { message?: string; code?: string };
  if (e.code === "42501") return e.message ? e.message : "Zugriff verweigert";
  if (e.code === "23P01") return "Konflikt: Ressource in diesem Zeitraum bereits belegt";
  return e.message ?? "Unerwarteter Fehler";
}
