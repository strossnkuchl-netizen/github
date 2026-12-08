import { supabase } from "./supabase";

export interface AiProposal {
  id: string;
  action_type: string;
  summary: string;
  status?: "pending" | "executed" | "rejected" | "failed" | "expired";
  error?: string;
}

export interface ExecutiveReply {
  success: boolean;
  answer: string;
  conversation_id: string;
  proposals: AiProposal[];
  tools_used: string[];
  model?: string;
}

export async function askExecutive(question: string, conversationId: string | null, mode: "text" | "voice") {
  const { data, error } = await supabase.functions.invoke<ExecutiveReply>("bigi-executive-ai", {
    body: { question, mode, conversation_id: conversationId ?? undefined },
  });
  if (error) {
    // FunctionsHttpError enthält den JSON-Body mit unserer deutschen Meldung
    const ctx = (error as { context?: Response }).context;
    const body = ctx ? await ctx.json().catch(() => null) : null;
    throw new Error(body?.error ?? "Assistent nicht verfügbar");
  }
  return data!;
}

export async function decideProposal(id: string, decision: "approved" | "rejected") {
  const { data, error } = await supabase.rpc("bigi_decide_action", { p_proposal_id: id, p_decision: decision });
  if (error) throw error;
  return data as { status: string; error?: string; result?: unknown };
}
