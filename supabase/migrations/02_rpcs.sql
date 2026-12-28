-- WardWatch RPCs.
-- Idempotent: safe to re-run (drop if exists / create or replace).
-- All RPCs are security definer + pinned search_path so they run as the
-- table owner (bypassing RLS) and are independent of the caller's search_path.
-- Parameters are copied into v_* locals before being used inside SQL
-- statements, because a parameter name that collides with a column name
-- (e.g. category / lat / lon / accuracy / photo_url / level / stop_id) is
-- ambiguous in PL/pgSQL SQL expressions.
-- Nothing here was tested on a real Supabase project.

-- Drop old signatures to avoid overload ambiguity when parameter lists changed.
drop function if exists public.submit_report(text, integer, double precision, double precision, double precision, text, uuid);
drop function if exists public.close_ticket(uuid, uuid, text, double precision, double precision, double precision);

-- ---------------------------------------------------------------------------
-- submit_report(category, severity, lat, lon, accuracy, photo_url, reporter_id, client_id)
-- Idempotency: if client_id is provided and a ticket with that client_id
-- already exists, return it (retry-safe, no duplicate/upvote).
-- Dedup: same category within 15 m and still open => upvote the existing
-- ticket and return it. Otherwise insert a new open ticket.
-- ---------------------------------------------------------------------------
create or replace function public.submit_report(
  category text,
  severity integer,
  lat double precision,
  lon double precision,
  accuracy double precision,
  photo_url text,
  reporter_id uuid,
  client_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_category text;
  v_severity integer;
  v_lat double precision;
  v_lon double precision;
  v_accuracy double precision;
  v_photo_url text;
  v_reporter_id uuid;
  v_client_id uuid;
  existing_id uuid;
  new_ticket record;
begin
  -- Input validation.
  if category is null or category not in (
    'pothole','damaged_road','drainage_sewage','stagnant_water','garbage_mosquito','streetlight','bus_crowding'
  ) then
    raise exception 'submit_report: invalid category';
  end if;
  if severity is null or severity < 1 or severity > 5 then
    raise exception 'submit_report: severity must be between 1 and 5';
  end if;
  if lat is null or lat < -90 or lat > 90 then
    raise exception 'submit_report: latitude out of range';
  end if;
  if lon is null or lon < -180 or lon > 180 then
    raise exception 'submit_report: longitude out of range';
  end if;
  if accuracy is null or accuracy < 0 then
    raise exception 'submit_report: accuracy must be >= 0';
  end if;
  if auth.uid() is null then
    raise exception 'submit_report: authentication required';
  end if;
  if reporter_id is null then
    raise exception 'submit_report: reporter_id is required';
  end if;
  if reporter_id <> auth.uid() then
    raise exception 'submit_report: reporter_id must match the authenticated user';
  end if;
  if not exists (select 1 from auth.users u where u.id = reporter_id) then
    raise exception 'submit_report: reporter does not exist';
  end if;

  v_category := category;
  v_severity := severity;
  v_lat := lat;
  v_lon := lon;
  v_accuracy := accuracy;
  v_photo_url := photo_url;
  v_reporter_id := reporter_id;
  v_client_id := client_id;

  -- Idempotency: a retried offline sync with the same client_id returns the
  -- original ticket without creating a duplicate or adding an upvote.
  if v_client_id is not null then
    select t.id into existing_id
    from public.tickets t
    where t.client_id = v_client_id
    limit 1;
    if existing_id is not null then
      return (select to_jsonb(t) from public.tickets t where t.id = existing_id);
    end if;
  end if;

  -- Serialize dedup per category so concurrent submits cannot both insert.
  perform pg_advisory_xact_lock(hashtext('wardwatch:submit_report:' || v_category));

  -- Re-check idempotency under the lock (concurrent retries).
  if v_client_id is not null then
    select t.id into existing_id
    from public.tickets t
    where t.client_id = v_client_id
    limit 1;
    if existing_id is not null then
      return (select to_jsonb(t) from public.tickets t where t.id = existing_id);
    end if;
  end if;

  -- Smart dedup: open ticket of same category within 15 m.
  existing_id := (
    select t.id
    from public.tickets t
    where t.category = v_category
      and t.status = 'open'
      and st_distance(
            t.location,
            ST_SetSRID(ST_MakePoint(v_lon, v_lat), 4326)::geography
          ) <= 15
    order by t.created_at asc
    limit 1
  );

  if existing_id is not null then
    update public.tickets
      set upvotes = upvotes + 1,
          updated_at = now()
    where id = existing_id;
    return (select to_jsonb(t) from public.tickets t where t.id = existing_id);
  end if;

  insert into public.tickets (client_id, reporter_id, category, severity, lat, lon, accuracy, photo_url)
  values (v_client_id, v_reporter_id, v_category, v_severity, v_lat, v_lon, v_accuracy, v_photo_url)
  returning * into new_ticket;

  return to_jsonb(new_ticket);
exception
  when unique_violation then
    -- Concurrent insert with same client_id: return the existing row.
    if v_client_id is not null then
      return (select to_jsonb(t) from public.tickets t where t.client_id = v_client_id);
    end if;
    raise;
end;
$$;

-- ---------------------------------------------------------------------------
-- close_ticket(ticket_id, authority_id, photo_url, lat, lon, accuracy, live_camera)
-- Rules (all enforced server-side):
--   - caller must be authenticated authority and authority_id must match auth.uid()
--   - ticket must exist and be open
--   - authority must be within 10 m of the ticket (proof coords)
--   - accuracy <= 50 (reject poor GPS accuracy)
--   - photo_url not null and live_camera must be true (live camera only)
-- On success: insert proof, set ticket status to 'pending_confirmation'.
-- ---------------------------------------------------------------------------
create or replace function public.close_ticket(
  ticket_id uuid,
  authority_id uuid,
  photo_url text,
  lat double precision,
  lon double precision,
  accuracy double precision,
  live_camera boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket_id uuid;
  v_authority_id uuid;
  v_photo_url text;
  v_lat double precision;
  v_lon double precision;
  v_accuracy double precision;
  v_live_camera boolean;
  t record;
begin
  if auth.uid() is null then
    raise exception 'close_ticket: authentication required';
  end if;
  if not public.is_authority(auth.uid()) then
    raise exception 'close_ticket: caller is not an authority';
  end if;
  if authority_id is null or authority_id <> auth.uid() then
    raise exception 'close_ticket: authority_id must match the authenticated user';
  end if;
  if ticket_id is null then
    raise exception 'close_ticket: ticket_id is required';
  end if;
  if live_camera is distinct from true then
    raise exception 'close_ticket: a live camera photo is required (gallery not allowed)';
  end if;
  if photo_url is null or btrim(photo_url) = '' then
    raise exception 'close_ticket: a live camera photo is required';
  end if;
  if lat is null or lat < -90 or lat > 90 then
    raise exception 'close_ticket: invalid latitude';
  end if;
  if lon is null or lon < -180 or lon > 180 then
    raise exception 'close_ticket: invalid longitude';
  end if;
  if accuracy is null or accuracy < 0 then
    raise exception 'close_ticket: invalid accuracy';
  end if;
  if accuracy > 50 then
    raise exception 'close_ticket: accuracy must be <= 50';
  end if;

  v_ticket_id := ticket_id;
  v_authority_id := auth.uid();
  v_photo_url := photo_url;
  v_lat := lat;
  v_lon := lon;
  v_accuracy := accuracy;
  v_live_camera := live_camera;

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id;
  if t is null then
    raise exception 'close_ticket: ticket not found';
  end if;
  if t.status <> 'open' then
    raise exception 'close_ticket: ticket is not open';
  end if;

  -- Authority (proof coords) must be within 10 m of the ticket.
  if st_distance(
        t.location,
        ST_SetSRID(ST_MakePoint(v_lon, v_lat), 4326)::geography
      ) > 10 then
    raise exception 'close_ticket: authority must be within 10 m of the ticket';
  end if;

  insert into public.proofs (ticket_id, authority_id, photo_url, lat, lon, accuracy, live_camera)
  values (v_ticket_id, v_authority_id, v_photo_url, v_lat, v_lon, v_accuracy, true);

  update public.tickets
    set status = 'pending_confirmation',
        updated_at = now()
  where id = v_ticket_id;

  return (select to_jsonb(tk) from public.tickets tk where tk.id = v_ticket_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- confirm_fix(ticket_id): set status to 'confirmed' if pending_confirmation.
-- Server-side auth: caller must be the ticket reporter (or an authority).
-- ---------------------------------------------------------------------------
create or replace function public.confirm_fix(ticket_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket_id uuid;
  t record;
begin
  if auth.uid() is null then
    raise exception 'confirm_fix: authentication required';
  end if;
  if ticket_id is null then
    raise exception 'confirm_fix: ticket_id is required';
  end if;
  v_ticket_id := ticket_id;

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id;
  if t is null then
    raise exception 'confirm_fix: ticket not found';
  end if;
  if t.status <> 'pending_confirmation' then
    raise exception 'confirm_fix: ticket is not pending_confirmation';
  end if;
  if t.reporter_id <> auth.uid() and not public.is_authority(auth.uid()) then
    raise exception 'confirm_fix: only the reporter or an authority can confirm this ticket';
  end if;

  update public.tickets
    set status = 'confirmed',
        updated_at = now()
  where id = v_ticket_id;

  return (select to_jsonb(tk) from public.tickets tk where tk.id = v_ticket_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- reopen_ticket(ticket_id): set status back to 'open'
-- (citizen reopens; also usable to reopen a confirmed ticket).
-- Server-side auth: caller must be the ticket reporter (or an authority).
-- ---------------------------------------------------------------------------
create or replace function public.reopen_ticket(ticket_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ticket_id uuid;
  t record;
begin
  if auth.uid() is null then
    raise exception 'reopen_ticket: authentication required';
  end if;
  if ticket_id is null then
    raise exception 'reopen_ticket: ticket_id is required';
  end if;
  v_ticket_id := ticket_id;

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id;
  if t is null then
    raise exception 'reopen_ticket: ticket not found';
  end if;
  if t.status not in ('pending_confirmation', 'confirmed') then
    raise exception 'reopen_ticket: ticket cannot be reopened from current status';
  end if;
  if t.reporter_id <> auth.uid() and not public.is_authority(auth.uid()) then
    raise exception 'reopen_ticket: only the reporter or an authority can reopen this ticket';
  end if;

  update public.tickets
    set status = 'open',
        updated_at = now()
  where id = v_ticket_id;

  return (select to_jsonb(tk) from public.tickets tk where tk.id = v_ticket_id);
end;
$$;

-- ---------------------------------------------------------------------------
-- check_bus_crowd(stop_id, level): insert a check-in expiring in 30 min.
-- Live updates come from the realtime publication on bus_checkins.
-- ---------------------------------------------------------------------------
create or replace function public.check_bus_crowd(stop_id text, level text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_stop_id text;
  v_level text;
  new_bus_checkin record;
begin
  if stop_id is null or btrim(stop_id) = '' then
    raise exception 'check_bus_crowd: stop_id is required';
  end if;
  if level is null or level not in ('low', 'moderate', 'overcrowded') then
    raise exception 'check_bus_crowd: invalid level';
  end if;
  if auth.uid() is null then
    raise exception 'check_bus_crowd: must be called by an authenticated user';
  end if;

  v_stop_id := stop_id;
  v_level := level;

  insert into public.bus_checkins (stop_id, user_id, level)
  values (v_stop_id, auth.uid(), v_level)
  returning * into new_bus_checkin;

  return to_jsonb(new_bus_checkin);
end;
$$;

-- ---------------------------------------------------------------------------
-- ticket_priority(ticket_id): base severity + upvotes, plus a boost for
-- stagnant_water / garbage_mosquito when within 200 m of a school or
-- streetlight and at night (local hour >= 22 or < 6).
-- ---------------------------------------------------------------------------
create or replace function public.ticket_priority(ticket_id uuid)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_ticket_id uuid;
  t record;
  night boolean;
  near_anchor boolean;
  prio integer;
begin
  v_ticket_id := ticket_id;
  select tk.* into t from public.tickets tk where tk.id = v_ticket_id;
  if t is null then
    raise exception 'ticket_priority: ticket not found';
  end if;

  prio := t.severity + t.upvotes;

  if t.category in ('stagnant_water', 'garbage_mosquito') then
    night := (extract(hour from (now() at time zone coalesce(nullif(current_setting('TimeZone', true), ''), 'UTC')))) >= 22
      or (extract(hour from (now() at time zone coalesce(nullif(current_setting('TimeZone', true), ''), 'UTC')))) < 6;
    near_anchor := exists (
      select 1
      from public.schools s
      where st_dwithin(s.location, t.location, 200)
    ) or exists (
      select 1
      from public.streetlights sl
      where st_dwithin(sl.location, t.location, 200)
    );
    if night and near_anchor then
      prio := prio + 5;
    end if;
  end if;

  return prio;
end;
$$;
