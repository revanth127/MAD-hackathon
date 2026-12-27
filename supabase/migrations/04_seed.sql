-- Seed data: anchor points for the priority boost.
-- (Auth users / service_role are provisioned outside this file.)

insert into public.schools (id, name, location) values
  ('school-central', 'Central School', ST_SetSRID(ST_MakePoint(-73.9857, 40.7484), 4326)::geography),
  ('school-north', 'Northgate School', ST_SetSRID(ST_MakePoint(-73.9700, 40.7900), 4326)::geography)
on conflict (id) do nothing;

insert into public.streetlights (id, name, location) values
  ('streetlight-1', 'Streetlight 1', ST_SetSRID(ST_MakePoint(-73.9800, 40.7500), 4326)::geography),
  ('streetlight-2', 'Streetlight 2', ST_SetSRID(ST_MakePoint(-73.9900, 40.7600), 4326)::geography)
on conflict (id) do nothing;

-- Example authority profile (requires a matching auth.users row).
-- insert into public.profiles (id, role) values ('<auth-user-uuid>', 'authority') on conflict (id) do nothing;
