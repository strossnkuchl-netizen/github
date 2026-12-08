import type { Session } from "@supabase/supabase-js";
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { supabase } from "@/services/supabase";
import type { Access } from "@/types/domain";

// Sicht der Oberfläche auf die Rechte des Benutzers. Sie entscheidet nur, was ANGEZEIGT wird:
// Jeder Vorgang wird serverseitig von RLS / RPCs / Edge Functions erneut geprüft.
interface AccessState {
  session: Session | null;
  access: Access | null;
  loading: boolean;
  can: (permission: string, locationId?: string | null) => boolean;
  refresh: () => Promise<void>;
  signOut: () => Promise<void>;
}

const Ctx = createContext<AccessState | null>(null);

export function AccessProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [access, setAccess] = useState<Access | null>(null);
  const [loading, setLoading] = useState(true);

  const loadAccess = useCallback(async (s: Session | null) => {
    if (!s) {
      setAccess(null);
      return;
    }
    const { data } = await supabase.rpc("bigi_my_access");
    setAccess((data as Access) ?? null);
  }, []);

  useEffect(() => {
    supabase.auth.getSession().then(async ({ data }) => {
      setSession(data.session);
      await loadAccess(data.session);
      setLoading(false);
    });
    const { data: sub } = supabase.auth.onAuthStateChange((_event, s) => {
      setSession(s);
      void loadAccess(s);
    });
    return () => sub.subscription.unsubscribe();
  }, [loadAccess]);

  const can = useCallback(
    (permission: string, locationId?: string | null) => {
      if (!access) return false;
      if (access.is_admin) return true;
      if (locationId && !access.locations.includes(locationId)) return false;
      return access.permissions.some(
        (p) => p.permission === permission && (!locationId || !p.location_id || p.location_id === locationId),
      );
    },
    [access],
  );

  const value = useMemo<AccessState>(
    () => ({
      session, access, loading, can,
      refresh: () => loadAccess(session),
      signOut: async () => {
        await supabase.auth.signOut();
        setAccess(null);
      },
    }),
    [session, access, loading, can, loadAccess],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAccess() {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error("useAccess außerhalb von AccessProvider");
  return ctx;
}
