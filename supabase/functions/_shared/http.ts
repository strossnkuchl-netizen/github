// Gemeinsame HTTP-Hilfsfunktionen aller BIGI Edge Functions.

const allowedOrigins = (Deno.env.get("BIGI_ALLOWED_ORIGINS") ?? "")
  .split(",")
  .map((o) => o.trim())
  .filter(Boolean);

/** CORS: nur die konfigurierten PWA-Origins. Anfragen ohne Origin (iPhone-Kurzbefehl, curl) brauchen kein CORS. */
export function corsHeaders(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin");
  if (!origin || !allowedOrigins.includes(origin)) return {};
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "86400",
    Vary: "Origin",
  };
}

export function replier(req: Request) {
  const cors = corsHeaders(req);
  return (data: unknown, status = 200) =>
    Response.json(data, {
      status,
      headers: { ...cors, "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" },
    });
}

export function preflight(req: Request): Response | null {
  if (req.method !== "OPTIONS") return null;
  return new Response(null, { status: 204, headers: corsHeaders(req) });
}

/** Liest einen JSON-Objekt-Body mit fester Größenbegrenzung. Gibt bei Ungültigkeit null zurück. */
export async function readJsonObject(req: Request, maxBytes = 64_000): Promise<Record<string, unknown> | null> {
  const text = await req.text();
  if (text.length > maxBytes) return null;
  try {
    const body = JSON.parse(text);
    if (!body || typeof body !== "object" || Array.isArray(body)) return null;
    return body as Record<string, unknown>;
  } catch {
    return null;
  }
}
