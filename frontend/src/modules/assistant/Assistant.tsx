import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { Icon } from "@/components/Icon";
import { Notice, PageHeader } from "@/components/ui";
import { useDictation, useSpeech } from "@/hooks/useVoice";
import { askExecutive, decideProposal, type AiProposal } from "@/services/ai";
import { errorMessage } from "@/services/supabase";

interface Message { role: "user" | "assistant"; text: string; proposals?: AiProposal[]; tools?: string[] }

const EXAMPLES = [
  "Quanto abbiamo fatturato questo mese?",
  "Confrontami Gigis e Bistro.",
  "Quali prodotti dobbiamo ordinare?",
  "Ricordati che Marco Rossi preferisce Garten 4 e, quando piove, S7.",
];

export function Assistant() {
  const [messages, setMessages] = useState<Message[]>([]);
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [voiceReplies, setVoiceReplies] = useState(false);
  const conversation = useRef<string | null>(null);
  const bottom = useRef<HTMLDivElement>(null);
  const speech = useSpeech();

  useEffect(() => bottom.current?.scrollIntoView({ behavior: "smooth" }), [messages, busy]);

  const send = useCallback(async (question: string, viaVoice = false) => {
    const q = question.trim();
    if (!q || busy) return;
    setInput("");
    setError(null);
    setBusy(true);
    setMessages((m) => [...m, { role: "user", text: q }]);
    try {
      const speak = viaVoice || voiceReplies;
      const res = await askExecutive(q, conversation.current, speak ? "voice" : "text");
      conversation.current = res.conversation_id;
      setMessages((m) => [...m, {
        role: "assistant", text: res.answer, tools: res.tools_used,
        proposals: res.proposals.map((p) => ({ ...p, status: "pending" as const })),
      }]);
      if (speak) speech.speak(res.answer);
    } catch (e) {
      setError(e instanceof Error ? e.message : errorMessage(e));
    } finally {
      setBusy(false);
    }
  }, [busy, voiceReplies, speech]);

  const dictation = useDictation(useCallback((text: string) => void send(text, true), [send]));

  async function decide(msgIndex: number, proposal: AiProposal, decision: "approved" | "rejected") {
    try {
      const res = await decideProposal(proposal.id, decision);
      const status = (res.status === "executed" ? "executed" : res.status) as AiProposal["status"];
      setMessages((ms) => ms.map((m, i) => i !== msgIndex ? m : {
        ...m, proposals: m.proposals?.map((p) => p.id === proposal.id ? { ...p, status, error: res.error } : p),
      }));
    } catch (e) {
      setError(errorMessage(e));
    }
  }

  const submit = (e: FormEvent) => { e.preventDefault(); void send(input); };

  return (
    <div className="flex h-[calc(100dvh-10rem)] flex-col md:h-[calc(100dvh-5rem)]">
      <PageHeader title="BIGI AI" subtitle="Assistente direzionale · risponde solo con i dati disponibili"
        actions={
          <label className="flex items-center gap-2 text-sm text-muted">
            <input type="checkbox" checked={voiceReplies} onChange={(e) => setVoiceReplies(e.target.checked)} className="accent-[rgb(var(--gold))]" />
            Risposte vocali
          </label>
        } />

      <div className="flex-1 space-y-4 overflow-y-auto pb-4" aria-live="polite">
        {!messages.length && (
          <div className="grid gap-2 sm:grid-cols-2">
            {EXAMPLES.map((ex) => (
              <button key={ex} className="card text-left text-sm hover:border-gold" onClick={() => void send(ex)}>«{ex}»</button>
            ))}
          </div>
        )}
        {messages.map((m, i) => (
          <div key={i} className={m.role === "user" ? "flex justify-end" : ""}>
            <div className={`max-w-[85%] rounded-xl px-4 py-3 text-sm ${m.role === "user" ? "bg-gold/15 text-ink" : "border border-line bg-surface"}`}>
              <p className="whitespace-pre-wrap">{m.text}</p>
              {m.role === "assistant" && (
                <div className="mt-2 flex items-center gap-3 text-[11px] text-muted">
                  {m.tools?.length ? <span>Fonti: {[...new Set(m.tools)].join(", ")}</span> : <span>Nessuno strumento dati usato</span>}
                  {speech.supported && <button onClick={() => speech.speak(m.text)} aria-label="Leggi ad alta voce"><Icon name="speaker" className="h-4 w-4" /></button>}
                </div>
              )}
              {m.proposals?.map((p) => (
                <div key={p.id} className="mt-3 rounded-lg border border-copper/50 bg-raised p-3">
                  <div className="label text-copper">Proposta · da confermare</div>
                  <p>{p.summary}</p>
                  {p.status === "pending" ? (
                    <div className="mt-2 flex gap-2">
                      <button className="btn-primary" onClick={() => void decide(i, p, "approved")}>Conferma</button>
                      <button className="btn-ghost" onClick={() => void decide(i, p, "rejected")}>Annulla</button>
                    </div>
                  ) : (
                    <p className={`mt-2 text-xs ${p.status === "executed" ? "text-ok" : p.status === "failed" ? "text-danger" : "text-muted"}`}>
                      {p.status === "executed" ? "Eseguita e registrata nell'audit" : p.status === "rejected" ? "Annullata" : p.status === "expired" ? "Scaduta" : `Non eseguita: ${p.error ?? ""}`}
                    </p>
                  )}
                </div>
              ))}
            </div>
          </div>
        ))}
        {busy && <div className="text-sm text-muted">BIGI sta analizzando…</div>}
        {error && <Notice>{error}</Notice>}
        <div ref={bottom} />
      </div>

      <form onSubmit={submit} className="flex items-end gap-2 border-t border-line pt-3">
        <textarea className="input min-h-[44px] flex-1 resize-none" rows={1} maxLength={4000}
          placeholder={dictation.listening ? dictation.interim || "Ti ascolto…" : "Scrivi una domanda a BIGI"}
          value={input} onChange={(e) => setInput(e.target.value)}
          onKeyDown={(e) => { if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); void send(input); } }} />
        {dictation.supported && (
          <button type="button" className={`btn-ghost h-11 w-11 p-0 ${dictation.listening ? "border-danger text-danger" : ""}`}
            onClick={dictation.listening ? dictation.stop : dictation.start} aria-label={dictation.listening ? "Interrompi dettatura" : "Detta la domanda"}>
            <Icon name="mic" />
          </button>
        )}
        <button className="btn-primary h-11 w-11 p-0" disabled={busy || !input.trim()} aria-label="Invia"><Icon name="send" /></button>
      </form>
      {dictation.error && <p className="mt-1 text-xs text-danger">{dictation.error}</p>}
    </div>
  );
}
