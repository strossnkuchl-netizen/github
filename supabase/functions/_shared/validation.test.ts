import { assertEquals } from "jsr:@std/assert@1";
import { int, isoDate, isoDateTime, parseQuestionRequest, uuid } from "./validation.ts";

Deno.test("rejects non-object bodies", () => {
  assertEquals(parseQuestionRequest(null), { ok: false, error: "Richiesta non valida" });
});

Deno.test("requires a question unless test=true", () => {
  assertEquals(parseQuestionRequest({}), { ok: false, error: "Domanda mancante" });
  assertEquals(parseQuestionRequest({ question: "   " }), { ok: false, error: "Domanda mancante" });
  const t = parseQuestionRequest({ test: true });
  assertEquals(t.ok && t.isTest, true);
});

Deno.test("a real question wins over test=true", () => {
  const r = parseQuestionRequest({ question: "Quanto abbiamo fatturato?", test: true });
  assertEquals(r.ok && r.isTest, false);
});

Deno.test("limits question length to 4000", () => {
  assertEquals(parseQuestionRequest({ question: "a".repeat(4000) }).ok, true);
  assertEquals(parseQuestionRequest({ question: "a".repeat(4001) }), { ok: false, error: "Domanda troppo lunga" });
});

Deno.test("mode defaults to voice (Shortcut contract)", () => {
  const r = parseQuestionRequest({ question: "ciao" });
  assertEquals(r.ok && r.mode, "voice");
  const t = parseQuestionRequest({ question: "ciao", mode: "text" });
  assertEquals(t.ok && t.mode, "text");
});

Deno.test("validates conversation_id", () => {
  assertEquals(parseQuestionRequest({ question: "x", conversation_id: "nope" }).ok, false);
  assertEquals(parseQuestionRequest({ question: "x", conversation_id: "6f1c1f2e-2b7a-4d7e-9a7e-0e0b2f6f9a11" }).ok, true);
});

Deno.test("argument validators", () => {
  assertEquals(uuid("x"), null);
  assertEquals(int(4, 1, 200), 4);
  assertEquals(int(4.5, 1, 200), null);
  assertEquals(int(0, 1, 200), null);
  assertEquals(isoDateTime("2026-12-03T20:30:00+01:00"), "2026-12-03T20:30:00+01:00");
  assertEquals(isoDateTime("2026-12-03T20:30:00"), null); // no offset → ambiguous
  assertEquals(isoDate("2026-12-07"), "2026-12-07");
  assertEquals(isoDate("07/12/2026"), null);
});
