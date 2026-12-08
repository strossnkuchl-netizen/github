// Minimaler Client für die OpenAI Responses API. Der Schlüssel verlässt nie das Backend.

export interface OpenAIResult {
  ok: boolean;
  status: number;
  data?: OpenAIResponse;
}

export interface OpenAIResponse {
  id?: string;
  model?: string;
  output?: OutputItem[];
  usage?: { input_tokens?: number; output_tokens?: number; total_tokens?: number };
  status?: string;
}

export interface OutputItem {
  type: string;
  id?: string;
  call_id?: string;
  name?: string;
  arguments?: string;
  content?: { type: string; text?: string }[];
  [key: string]: unknown;
}

export function model(): string {
  // Konfigurierbar: Verfügbarkeit im API-Konto prüfen (Blueprint §8.2).
  return Deno.env.get("OPENAI_MODEL") || "gpt-6-luna";
}

export async function createResponse(body: Record<string, unknown>, timeoutMs = 30_000): Promise<OpenAIResult> {
  const apiKey = Deno.env.get("OPENAI_API_KEY");
  if (!apiKey) return { ok: false, status: 0 };
  const base = (Deno.env.get("OPENAI_BASE_URL") || "https://api.openai.com/v1").replace(/\/$/, "");
  const response = await fetch(`${base}/responses`, {
    method: "POST",
    headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({ model: model(), store: false, ...body }),
    signal: AbortSignal.timeout(timeoutMs),
  });
  if (!response.ok) return { ok: false, status: response.status };
  return { ok: true, status: response.status, data: await response.json() };
}

export function outputText(data: OpenAIResponse | undefined): string {
  return (data?.output ?? [])
    .flatMap((item) => item.content ?? [])
    .filter((c) => c.type === "output_text" && typeof c.text === "string")
    .map((c) => c.text)
    .join("\n")
    .trim();
}
