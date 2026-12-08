-- Testdaten: zwei Standorte, eine Geschäftsleitung, zwei Mitarbeitende.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000a001', 'geschaeftsleitung@example.test'),
  ('00000000-0000-0000-0000-00000000e001', 'staff.gigis@example.test'),
  ('00000000-0000-0000-0000-00000000e002', 'staff.bistro@example.test');

insert into public.profiles (id, full_name, role) values
  ('00000000-0000-0000-0000-00000000a001', 'Geschäftsleitung', 'admin'),
  ('00000000-0000-0000-0000-00000000e001', 'Marco Mitarbeiter', 'employee'),
  ('00000000-0000-0000-0000-00000000e002', 'Luca Mitarbeiter', 'employee');

insert into public.locations (id, name) values
  ('10000000-0000-0000-0000-000000000001', 'Bistro by Backificio'),
  ('10000000-0000-0000-0000-000000000002', 'Gigis');

insert into public.suppliers (id, name) values ('20000000-0000-0000-0000-000000000001', 'Testlieferant');
insert into public.products (id, name, unit, purchase_price) values
  ('30000000-0000-0000-0000-000000000001', 'Vodka 1L', 'bt', 12.5000),
  ('30000000-0000-0000-0000-000000000002', 'Zitronen', 'kg', 2.0000);
