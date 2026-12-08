// Vertragstest für den iPhone-Kurzbefehl: simuliert Supabase (Auth + PostgREST) und OpenAI.
import { assertEquals } from "jsr:@std/assert@1";

const calls: { path: string; body: unknown }[] = [];
let role = "admin";
let rateLimited = false;

const mock = Deno.serve({ port: 0, onListen() {} }, async (req) => {
  const url = new URL(req.url);
  const body = req.method === "POST" ? await req.json().catch(() => null) : null;
  calls.push({ path: url.pathname, body });
  if (url.pathname === "/auth/v1/user") {
    return req.headers.get("Authorization") === "Bearer valid-token-123456789"
      ? Response.json({ id: "00000000-0000-0000-0000-00000000a001", aud: "authenticated", role: "authenticated" })
      : Response.json({ message: "invalid JWT" }, { status: 401 });
  }
  if (url.pathname === "/rest/v1/profiles") return Response.json({ role });
  if (url.pathname === "/rest/v1/rpc/bigi_ai_begin_request") return Response.json(rateLimited ? null : "11111111-1111-1111-1111-111111111111");
  if (url.pathname === "/rest/v1/rpc/bigi_ai_end_request") return new Response(null, { status: 204 });
  if (url.pathname === "/openai/responses") {
    return Response.json({
      model: "test-model",
      output: [{ type: "message", content: [{ type: "output_text", text: "Verbindung bestätigt." }] }],
      usage: { input_tokens: 10, output_tokens: 5, total_tokens: 15 },
    });
  }
  return new Response("not found", { status: 404 });
});

const base = `http://localhost:${mock.addr.port}`;
Deno.env.set("SUPABASE_URL", base);
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
Deno.env.set("OPENAI_API_KEY", "sk-test");
Deno.env.set("OPENAI_BASE_URL", `${base}/openai`);
const { handler } = await import("./handler.ts");

const post = (body: unknown, token = "valid-token-123456789") =>
  handler(new Request("http://localhost/functions/v1/bigi-ai-engine-v2", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  }));

Deno.test({ name: "Kurzbefehl-Vertrag", sanitizeResources: false, sanitizeOps: false }, async (t) => {
  await t.step("test=true liefert die dokumentierten Felder", async () => {
    const res = await post({ test: true });
    assertEquals(res.status, 200);
    const json = await res.json();
    assertEquals(Object.keys(json).sort(), ["answer", "engine", "mode", "model", "success", "usage"]);
    assertEquals(json.success, true);
    assertEquals(json.mode, "executive_test");
    assertEquals(json.answer, "Verbindung bestätigt.");
  });

  await t.step("diktierte Frage wird mit store:false und 800 Tokens weitergeleitet", async () => {
    const res = await post({ question: "Wie viel Umsatz haben wir diesen Monat gemacht?", test: false });
    assertEquals((await res.json()).mode, "executive_voice");
    const sent = calls.findLast((c) => c.path === "/openai/responses")!.body as Record<string, unknown>;
    assertEquals(sent.input, "Wie viel Umsatz haben wir diesen Monat gemacht?");
    assertEquals(sent.store, false);
    assertEquals(sent.max_output_tokens, 800);
  });

  await t.step("Fehler werden kontrolliert behandelt", async () => {
    assertEquals((await post({ question: "x" }, "wrong-token-123456789")).status, 401);
    assertEquals((await post("not json")).status, 400);
    assertEquals((await post({})).status, 400);
    assertEquals((await post({ question: "a".repeat(4001) })).status, 400);
    const get = await handler(new Request("http://localhost/", { method: "GET" }));
    assertEquals(get.status, 405);
    const noAuth = await handler(new Request("http://localhost/", { method: "POST", body: "{}" }));
    assertEquals(noAuth.status, 401);
  });

  await t.step("Mitarbeitende werden abgewiesen", async () => {
    role = "employee";
    assertEquals((await post({ question: "hallo" })).status, 403);
    role = "admin";
  });

  await t.step("Ratenlimit → 429", async () => {
    rateLimited = true;
    assertEquals((await post({ question: "hallo" })).status, 429);
    rateLimited = false;
  });

  await mock.shutdown();
});
