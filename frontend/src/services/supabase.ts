import { createClient } from "@supabase/supabase-js";

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY as string | undefined;

export const configured = Boolean(url && key);

// Only the publishable key is ever shipped to the browser. Sessions use
// short-lived JWTs refreshed automatically; no password is stored.
export const supabase = createClient(url ?? "http://localhost:54321", key ?? "missing", {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false },
});

/** Turns Supabase/PostgREST errors into a readable Italian message. */
export function errorMessage(error: unknown): string {
  if (!error) return "";
  if (typeof error === "string") return error;
  const e = error as { message?: string; code?: string };
  if (e.code === "42501") return e.message?.includes("Permesso") ? e.message : "Permesso negato";
  if (e.code === "23P01") return "Conflitto: risorsa già occupata in questa fascia oraria";
  return e.message ?? "Errore imprevisto";
}
