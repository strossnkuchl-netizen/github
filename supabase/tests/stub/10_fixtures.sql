-- Test fixtures: two locations, one admin, two employees.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000a001', 'direzione@example.test'),
  ('00000000-0000-0000-0000-00000000e001', 'staff.gigis@example.test'),
  ('00000000-0000-0000-0000-00000000e002', 'staff.bistro@example.test');

insert into public.profiles (id, full_name, role) values
  ('00000000-0000-0000-0000-00000000a001', 'Direzione', 'admin'),
  ('00000000-0000-0000-0000-00000000e001', 'Marco Dipendente', 'employee'),
  ('00000000-0000-0000-0000-00000000e002', 'Luca Dipendente', 'employee');

insert into public.locations (id, name) values
  ('10000000-0000-0000-0000-000000000001', 'Bistro by Backificio'),
  ('10000000-0000-0000-0000-000000000002', 'Gigis');

insert into public.suppliers (id, name) values ('20000000-0000-0000-0000-000000000001', 'Fornitore Test');
insert into public.products (id, name, unit, purchase_price) values
  ('30000000-0000-0000-0000-000000000001', 'Vodka 1L', 'bt', 12.5000),
  ('30000000-0000-0000-0000-000000000002', 'Limoni', 'kg', 2.0000);
