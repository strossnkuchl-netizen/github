import { useState, type FormEvent } from "react";
import { Notice } from "@/components/ui";
import { configured, errorMessage, supabase } from "@/services/supabase";

export function Login() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (error) setError(error.message === "Invalid login credentials" ? "Ungültige Zugangsdaten" : errorMessage(error));
  }

  return (
    <div className="flex min-h-full items-center justify-center px-4">
      <form onSubmit={submit} className="card w-full max-w-sm p-8">
        <div className="mb-8 text-center">
          <div className="font-display text-5xl font-semibold tracking-[0.3em] text-gold">BIGI</div>
          <div className="mt-1 text-[11px] uppercase tracking-[0.35em] text-muted">Business Intelligence</div>
          <div className="mx-auto mt-4 h-px w-24 bg-copper" />
        </div>
        {!configured && <div className="mb-4"><Notice kind="info">VITE_SUPABASE_URL und VITE_SUPABASE_PUBLISHABLE_KEY konfigurieren.</Notice></div>}
        <label className="label" htmlFor="email">E-Mail</label>
        <input id="email" className="input mb-4" type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
        <label className="label" htmlFor="password">Passwort</label>
        <input id="password" className="input mb-6" type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />
        {error && <div className="mb-4"><Notice>{error}</Notice></div>}
        <button className="btn-primary w-full" disabled={busy}>{busy ? "Anmeldung…" : "Anmelden"}</button>
        <p className="mt-6 text-center text-[11px] text-muted">Bistro by Backificio · Gigis — BIGI SRL</p>
      </form>
    </div>
  );
}
