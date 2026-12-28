-- WardWatch backend schema.
-- Idempotent: safe to re-run (drop-if-exists / create or replace / on conflict).
-- Nothing here was tested on a real Supabase project.

-- PostGIS extension (required on Supabase).
create extension if not exists postgis;

-- ---------------------------------------------------------------------------
-- profiles (role lookup; also allows authority checks via auth.users metadata)
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'citizen'
    check (role in ('citizen', 'authority')),
  created_at timestamptz not null default now()
);

-- Anchor points used for the priority boost (schools / streetlights).
create table if not exists public.schools (
  id text primary key,
  name text not null,
  location geography(point, 4326)
);

create table if not exists public.streetlights (
  id text primary key,
  name text not null,
  location geography(point, 4326)
);

-- ---------------------------------------------------------------------------
-- tickets
-- Note: a PostGIS geography column `location` is kept in sync with lat/lon
-- (the contract tables list lat/lon; the spatial RPCs need geometry).
-- client_id is a client-generated UUID used for offline-sync idempotency.
-- ---------------------------------------------------------------------------
create table if not exists public.tickets (
  id uuid primary key default gen_random_uuid(),
  client_id uuid,
  reporter_id uuid not null references auth.users(id),
  category text not null check (category in ('pothole','damaged_road','drainage_sewage','stagnant_water','garbage_mosquito','streetlight','bus_crowding')),
  severity integer not null check (severity between 1 and 5),
  photo_url text,
  lat double precision not null,
  lon double precision not null,
  accuracy double precision not null default 0,
  status text not null default 'open' check (status in ('open','pending_confirmation','confirmed','rejected')),
  upvotes integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  location geography(point, 4326)
);

-- Idempotent column/index adds for existing databases.
alter table public.tickets add column if not exists client_id uuid;
create unique index if not exists tickets_client_id_uidx on public.tickets (client_id) where client_id is not null;

-- Keep location in sync with lat/lon.
create or replace function public.sync_ticket_location()
returns trigger
language plpgsql
as $$
begin
  new.location := ST_SetSRID(ST_MakePoint(new.lon, new.lat), 4326)::geography;
  return new;
end;
$$;

drop trigger if exists tickets_set_location on public.tickets;
create trigger tickets_set_location
  before insert or update of lat, lon
  on public.tickets
  for each row execute function public.sync_ticket_location();

-- Indexes.
create index if not exists tickets_category_open_idx on public.tickets (category) where status = 'open';
create index if not exists tickets_location_idx on public.tickets using gist (location);

-- ---------------------------------------------------------------------------
-- proofs
-- ---------------------------------------------------------------------------
create table if not exists public.proofs (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.tickets(id) on delete cascade,
  authority_id uuid not null references auth.users(id),
  photo_url text not null,
  lat double precision not null,
  lon double precision not null,
  accuracy double precision not null,
  taken_at timestamptz not null default now(),
  live_camera boolean not null default false
);

create index if not exists proofs_ticket_id_idx on public.proofs (ticket_id);

-- ---------------------------------------------------------------------------
-- bus_checkins
-- ---------------------------------------------------------------------------
create table if not exists public.bus_checkins (
  id uuid primary key default gen_random_uuid(),
  stop_id text not null,
  user_id uuid not null references auth.users(id),
  level text not null check (level in ('low','moderate','overcrowded')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 minutes'
);

create index if not exists bus_checkins_stop_idx on public.bus_checkins (stop_id);

-- ---------------------------------------------------------------------------
-- is_authority(uid): role check on auth.users (raw_app_metadata) or profiles.
-- SECURITY DEFINER so RLS policies can call it without direct auth.users access.
-- ---------------------------------------------------------------------------
create or replace function public.is_authority(uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from auth.users u
    where u.id = uid
      and coalesce(u.raw_app_metadata ->> 'role', '') = 'authority'
  )
  or exists (
    select 1 from public.profiles p
    where p.id = uid
      and p.role = 'authority'
  );
$$;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.tickets enable row level security;
alter table public.proofs enable row level security;
alter table public.bus_checkins enable row level security;

-- profiles: users may read their own profile. (Authority checks use is_authority().)
drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_authority(auth.uid()));

drop policy if exists profiles_insert_own on public.profiles;
create policy profiles_insert_own on public.profiles
  for insert to authenticated
  with check (id = auth.uid() and role = 'citizen');

-- tickets: select for authenticated; insert for authenticated (reporter = auth.uid()); update for owner or authority; delete not allowed.
drop policy if exists tickets_select on public.tickets;
create policy tickets_select on public.tickets
  for select to authenticated
  using (true);

drop policy if exists tickets_insert on public.tickets;
create policy tickets_insert on public.tickets
  for insert to authenticated
  with check (reporter_id = auth.uid());

drop policy if exists tickets_update on public.tickets;
create policy tickets_update on public.tickets
  for update to authenticated
  using (auth.uid() = reporter_id or public.is_authority(auth.uid()))
  with check (auth.uid() = reporter_id or public.is_authority(auth.uid()));

-- No delete policy on tickets (delete not allowed).

-- proofs: select for authenticated; insert for authority only (checked in the RPC too).
drop policy if exists proofs_select on public.proofs;
create policy proofs_select on public.proofs
  for select to authenticated
  using (true);

drop policy if exists proofs_insert on public.proofs;
create policy proofs_insert on public.proofs
  for insert to authenticated
  with check (public.is_authority(auth.uid()) and authority_id = auth.uid());

-- bus_checkins: select for authenticated (expired rows are hidden: now() > expires_at expires them),
-- insert for authenticated (user_id = auth.uid()).
drop policy if exists bus_checkins_select on public.bus_checkins;
create policy bus_checkins_select on public.bus_checkins
  for select to authenticated
  using (now() <= expires_at);

drop policy if exists bus_checkins_insert on public.bus_checkins;
create policy bus_checkins_insert on public.bus_checkins
  for insert to authenticated
  with check (user_id = auth.uid());

-- Grants for the Supabase built-in roles (anon, authenticated, service_role).
-- RLS policies above still restrict rows.
grant usage on schema public to anon, authenticated, service_role;
grant select on all tables in schema public to anon, authenticated, service_role;
grant insert, update on all tables in schema public to authenticated, service_role;
