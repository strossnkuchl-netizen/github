// Pure request validation (unit-tested in validation.test.ts).

export const MAX_QUESTION_LENGTH = 4000;

export type QuestionRequest =
  | { ok: true; question: string; isTest: boolean; mode: "voice" | "text"; conversationId: string | null }
  | { ok: false; error: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function parseQuestionRequest(body: Record<string, unknown> | null): QuestionRequest {
  if (!body) return { ok: false, error: "Richiesta non valida" };

  const question = typeof body.question === "string" ? body.question.replaceAll("\0", "").trim() : "";
  const isTest = !question && body.test === true;
  if (!question && !isTest) return { ok: false, error: "Domanda mancante" };
  if (question.length > MAX_QUESTION_LENGTH) return { ok: false, error: "Domanda troppo lunga" };

  // Default "voice" keeps the iPhone Shortcut contract unchanged.
  const mode = body.mode === "text" ? "text" : "voice";

  let conversationId: string | null = null;
  if (body.conversation_id !== undefined && body.conversation_id !== null) {
    if (typeof body.conversation_id !== "string" || !UUID.test(body.conversation_id)) {
      return { ok: false, error: "conversation_id non valido" };
    }
    conversationId = body.conversation_id;
  }

  return { ok: true, question, isTest, mode, conversationId };
}

/** Narrow, explicit check of a tool argument object against simple rules. */
export function str(v: unknown, max = 200): string | null {
  return typeof v === "string" && v.trim().length > 0 && v.length <= max ? v.trim() : null;
}
export function uuid(v: unknown): string | null {
  return typeof v === "string" && UUID.test(v) ? v : null;
}
export function int(v: unknown, min: number, max: number): number | null {
  return typeof v === "number" && Number.isInteger(v) && v >= min && v <= max ? v : null;
}
export function isoDateTime(v: unknown): string | null {
  if (typeof v !== "string" || v.length > 40) return null;
  // must carry an explicit offset or Z, so the instant is unambiguous
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|[+-]\d{2}:\d{2})$/.test(v)) return null;
  return Number.isNaN(Date.parse(v)) ? null : v;
}
export function isoDate(v: unknown): string | null {
  if (typeof v !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return null;
  return Number.isNaN(Date.parse(v + "T00:00:00Z")) ? null : v;
}
