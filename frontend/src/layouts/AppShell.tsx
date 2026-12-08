import { NavLink, Outlet } from "react-router-dom";
import { Icon } from "@/components/Icon";
import { useTheme } from "@/hooks/useTheme";
import { useAccess } from "@/security/AccessContext";

interface NavItem { to: string; label: string; icon: string; visible: boolean }

export function AppShell() {
  const { access, can, signOut, session } = useAccess();
  const { theme, toggle } = useTheme();
  const admin = !!access?.is_admin;

  const items: NavItem[] = [
    { to: "/", label: "Dashboard", icon: "dashboard", visible: true },
    { to: "/ai", label: "BIGI AI", icon: "ai", visible: admin },
    { to: "/reservierungen", label: "Reservierungen", icon: "calendar", visible: can("reservations.manage") },
    { to: "/tischplaene", label: "Tischpläne", icon: "floor", visible: can("reservations.manage") || can("floor_plan.edit") },
    { to: "/personal", label: admin ? "Personal" : "Meine Schichten", icon: "staff", visible: admin || can("shifts.view_own") },
    { to: "/lager", label: "Lager", icon: "box", visible: can("warehouse.read") },
    { to: "/einstellungen", label: "Einstellungen", icon: "settings", visible: admin },
    { to: "/audit", label: "Audit", icon: "audit", visible: admin },
  ].filter((i) => i.visible);

  const link = ({ isActive }: { isActive: boolean }) =>
    `flex items-center gap-3 rounded-lg px-3 py-2 text-sm transition ${isActive ? "bg-raised text-gold" : "text-muted hover:bg-raised hover:text-ink"}`;

  return (
    <div className="flex min-h-full">
      <aside className="sticky top-0 hidden h-screen w-60 shrink-0 flex-col border-r border-line bg-surface p-4 md:flex">
        <div className="mb-8 px-2">
          <div className="font-display text-2xl font-semibold tracking-[0.25em] text-gold">BIGI</div>
          <div className="text-[10px] uppercase tracking-[0.3em] text-muted">Business Intelligence</div>
        </div>
        <nav className="flex flex-1 flex-col gap-1" aria-label="Hauptnavigation">
          {items.map((i) => (
            <NavLink key={i.to} to={i.to} end={i.to === "/"} className={link}>
              <Icon name={i.icon} /> {i.label}
            </NavLink>
          ))}
        </nav>
        <div className="mt-4 border-t border-line pt-4 text-xs text-muted">
          <div className="truncate px-2">{session?.user.email}</div>
          <div className="px-2 text-[10px] uppercase tracking-wider">{admin ? "Geschäftsleitung" : "Personal"}</div>
          <div className="mt-3 flex gap-2">
            <button className="btn-ghost flex-1" onClick={toggle} aria-label="Design wechseln">
              <Icon name={theme === "dark" ? "sun" : "moon"} className="h-4 w-4" />
            </button>
            <button className="btn-ghost flex-1" onClick={() => void signOut()} aria-label="Abmelden">
              <Icon name="logout" className="h-4 w-4" />
            </button>
          </div>
        </div>
      </aside>

      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-20 flex items-center justify-between border-b border-line bg-surface/90 px-4 py-3 backdrop-blur md:hidden"
                style={{ paddingTop: "max(0.75rem, env(safe-area-inset-top))" }}>
          <div className="font-display text-xl font-semibold tracking-[0.25em] text-gold">BIGI</div>
          <div className="flex gap-2">
            <button className="btn-ghost px-2" onClick={toggle} aria-label="Design wechseln"><Icon name={theme === "dark" ? "sun" : "moon"} className="h-4 w-4" /></button>
            <button className="btn-ghost px-2" onClick={() => void signOut()} aria-label="Abmelden"><Icon name="logout" className="h-4 w-4" /></button>
          </div>
        </header>
        <main className="fade-in mx-auto w-full max-w-6xl flex-1 px-4 pb-28 pt-6 md:px-8 md:pb-10">
          <Outlet />
        </main>
        <nav className="fixed inset-x-0 bottom-0 z-20 flex justify-around border-t border-line bg-surface/95 backdrop-blur md:hidden"
             style={{ paddingBottom: "env(safe-area-inset-bottom)" }} aria-label="Hauptnavigation">
          {items.slice(0, 5).map((i) => (
            <NavLink key={i.to} to={i.to} end={i.to === "/"}
              className={({ isActive }) => `flex flex-1 flex-col items-center gap-0.5 py-2 text-[10px] ${isActive ? "text-gold" : "text-muted"}`}>
              <Icon name={i.icon} /> {i.label}
            </NavLink>
          ))}
        </nav>
      </div>
    </div>
  );
}
