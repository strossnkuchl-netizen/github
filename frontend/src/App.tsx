import { Navigate, Route, Routes } from "react-router-dom";
import { Spinner } from "@/components/ui";
import { useTheme } from "@/hooks/useTheme";
import { AppShell } from "@/layouts/AppShell";
import { Assistant } from "@/modules/assistant/Assistant";
import { Audit } from "@/modules/audit/Audit";
import { Dashboard } from "@/modules/dashboard/Dashboard";
import { FloorPlan } from "@/modules/floor-plan/FloorPlan";
import { Reservations } from "@/modules/reservations/Reservations";
import { Settings } from "@/modules/settings/Settings";
import { Staff } from "@/modules/staff/Staff";
import { Warehouse } from "@/modules/warehouse/Warehouse";
import { Login } from "@/pages/Login";
import { useAccess } from "@/security/AccessContext";

export function App() {
  useTheme();
  const { session, access, loading } = useAccess();
  if (loading) return <div className="flex h-full items-center justify-center"><Spinner /></div>;
  if (!session) return <Login />;
  if (!access) return <div className="flex h-full items-center justify-center"><Spinner label="Berechtigungen werden geprüft…" /></div>;
  const admin = access.is_admin;

  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route index element={<Dashboard />} />
        {admin && <Route path="ai" element={<Assistant />} />}
        <Route path="reservierungen" element={<Reservations />} />
        <Route path="tischplaene" element={<FloorPlan />} />
        <Route path="personal" element={<Staff />} />
        <Route path="lager" element={<Warehouse />} />
        {admin && <Route path="einstellungen" element={<Settings />} />}
        {admin && <Route path="audit" element={<Audit />} />}
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  );
}
