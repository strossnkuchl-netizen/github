import { supabase } from "@/services/supabase";
import { useAccess } from "@/security/AccessContext";
import type { Location } from "@/types/domain";
import { unwrap, useAsync } from "./useAsync";

/** Locations the current user may work on (all for admin, assigned ones for staff). */
export function useLocations() {
  const { access } = useAccess();
  return useAsync<Location[]>(async () => {
    if (!access) return [];
    const rows = unwrap(await supabase.from("locations").select("id, name").order("name")) ?? [];
    return access.is_admin ? rows : rows.filter((l) => access.locations.includes(l.id));
  }, [access]);
}

export function locationAccent(name: string | undefined) {
  return name?.toLowerCase().includes("gigi") ? "text-gigis" : "text-gold";
}
