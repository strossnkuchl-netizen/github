export interface Location { id: string; name: string }

export interface Access {
  user_id: string;
  is_admin: boolean;
  employee_id: string | null;
  locations: string[];
  permissions: { permission: string; location_id: string | null }[];
}

export type TableShape = "square" | "rectangle" | "round" | "oval" | "high" | "long";

export interface RestaurantTable {
  id: string; location_id: string; area_id: string; code: string; display_number: string | null;
  shape: TableShape; seats: number; status: "available" | "unavailable"; active: boolean;
}

export interface FloorElement {
  id: string; version_id: string; element_type: "table" | "counter" | "entrance" | "wall" | "passage" | "label" | "area";
  table_id: string | null; area_id: string | null; label: string | null;
  x: number; y: number; width: number; height: number; rotation: number; z_index: number;
}

export interface FloorVersion {
  id: string; location_id: string; name: string; season: string | null; is_active: boolean;
  canvas_width: number; canvas_height: number; created_at: string;
}

export interface TableStatus {
  table_id: string; code: string; state: "free" | "occupied" | "reserved" | "vip" | "unavailable";
  reservation_id: string | null; guest_name: string | null; party_size: number | null; starts_at: string | null; vip_level: string | null;
}

export interface Reservation {
  id: string; location_id: string; customer_id: string | null; guest_name: string; guest_phone: string | null;
  party_size: number; starts_at: string; ends_at: string; status: string; special_requests: string | null; notes: string | null;
  source: string; reservation_tables?: { restaurant_tables: { code: string } | null }[];
}

export interface StaffPlan {
  id: string; location_id: string | null; week_start: string; version: number;
  status: "draft" | "proposed" | "approved" | "published" | "archived"; source: string; notes: string | null;
}

export interface Shift {
  id: string; plan_id: string; employee_id: string; location_id: string; work_date: string;
  starts_at: string; ends_at: string; role: string | null; status: string; net_minutes: number;
}

export interface Employee {
  id: string; profile_id: string | null; first_name: string; last_name: string; role_title: string | null; active: boolean;
}

export interface ValidationIssue {
  severity: "error" | "warning" | "info"; code: string; employee_id: string | null; work_date: string | null; message: string;
}
