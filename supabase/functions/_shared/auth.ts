// Authentication: every request is verified server-side with the caller's JWT.
// The Supabase client is created with the USER's token (never the service key),
// so every query the function makes is subject to the same RLS as the user.
import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";

export type Role = "admin" | "employee";

export interface AuthContext {
  supabase: SupabaseClient;
  user: User;
  role: Role;
}

export type AuthResult =
  | { ok: true; ctx: AuthContext }
  | { ok: false; status: number; error: string };

export async function authenticate(req: Request): Promise<AuthResult> {
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ") || authorization.length < 20) {
    return { ok: false, status: 401, error: "Accesso non autorizzato" };
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anonKey) return { ok: false, status: 500, error: "Configurazione mancante" };

  const supabase = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: { user }, error: authError } = await supabase.auth.getUser(authorization.slice(7));
  if (authError || !user) return { ok: false, status: 401, error: "Sessione non valida" };

  const { data: profile, error: profileError } = await supabase
    .from("profiles")
    .select("role")
    .eq("id", user.id)
    .single();
  if (profileError || !profile) return { ok: false, status: 403, error: "Profilo non trovato" };

  const role: Role = profile.role === "admin" ? "admin" : "employee";
  return { ok: true, ctx: { supabase, user, role } };
}

/** Rate limit + usage log (server-side, see bigi_ai_begin_request). */
export async function beginAiRequest(supabase: SupabaseClient, fn: string): Promise<string | null | "error"> {
  const { data, error } = await supabase.rpc("bigi_ai_begin_request", { p_function: fn });
  if (error) return "error";
  return (data as string | null) ?? null;
}

export async function endAiRequest(
  supabase: SupabaseClient,
  id: string,
  status: "success" | "error" | "rejected",
  info: { model?: string; usage?: { input_tokens?: number; output_tokens?: number }; latencyMs?: number; details?: unknown } = {},
): Promise<void> {
  await supabase.rpc("bigi_ai_end_request", {
    p_id: id,
    p_status: status,
    p_model: info.model ?? null,
    p_input_tokens: info.usage?.input_tokens ?? null,
    p_output_tokens: info.usage?.output_tokens ?? null,
    p_latency_ms: info.latencyMs ?? null,
    p_details: info.details ?? null,
  });
}
