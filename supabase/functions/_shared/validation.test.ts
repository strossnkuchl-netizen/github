import { assertEquals } from "jsr:@std/assert@1";
import { int, isoDate, isoDateTime, parseQuestionRequest, uuid } from "./validation.ts";

Deno.test("lehnt Bodies ab, die keine Objekte sind", () => {
  assertEquals(parseQuestionRequest(null), { ok: false, error: "Ungültige Anfrage" });
});

Deno.test("verlangt eine Frage, außer bei test=true", () => {
  assertEquals(parseQuestionRequest({}), { ok: false, error: "Frage fehlt" });
  assertEquals(parseQuestionRequest({ question: "   " }), { ok: false, error: "Frage fehlt" });
  const t = parseQuestionRequest({ test: true });
  assertEquals(t.ok && t.isTest, true);
});

Deno.test("eine echte Frage hat Vorrang vor test=true", () => {
  const r = parseQuestionRequest({ question: "Wie viel Umsatz haben wir gemacht?", test: true });
  assertEquals(r.ok && r.isTest, false);
});

Deno.test("begrenzt die Fragelänge auf 4000", () => {
  assertEquals(parseQuestionRequest({ question: "a".repeat(4000) }).ok, true);
  assertEquals(parseQuestionRequest({ question: "a".repeat(4001) }), { ok: false, error: "Frage zu lang" });
});

Deno.test("mode ist standardmäßig voice (Kurzbefehl-Vertrag)", () => {
  const r = parseQuestionRequest({ question: "hallo" });
  assertEquals(r.ok && r.mode, "voice");
  const t = parseQuestionRequest({ question: "hallo", mode: "text" });
  assertEquals(t.ok && t.mode, "text");
});

Deno.test("prüft conversation_id", () => {
  assertEquals(parseQuestionRequest({ question: "x", conversation_id: "nope" }).ok, false);
  assertEquals(parseQuestionRequest({ question: "x", conversation_id: "6f1c1f2e-2b7a-4d7e-9a7e-0e0b2f6f9a11" }).ok, true);
});

Deno.test("Argumentprüfer", () => {
  assertEquals(uuid("x"), null);
  assertEquals(int(4, 1, 200), 4);
  assertEquals(int(4.5, 1, 200), null);
  assertEquals(int(0, 1, 200), null);
  assertEquals(isoDateTime("2026-12-03T20:30:00+01:00"), "2026-12-03T20:30:00+01:00");
  assertEquals(isoDateTime("2026-12-03T20:30:00"), null); // kein Offset → mehrdeutig
  assertEquals(isoDate("2026-12-07"), "2026-12-07");
  assertEquals(isoDate("07/12/2026"), null);
});
