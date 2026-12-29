-- Keep civic mutations behind the validated SECURITY DEFINER RPCs.
-- Run after 01..04. The signatures consumed by Flutter remain unchanged.
begin;

revoke insert, update, delete, truncate on table
  public.tickets, public.proofs, public.bus_checkins,
  public.schools, public.streetlights
from public, anon, authenticated;

-- A receipt represents every accepted submission, including merged reports.
-- Scope its idempotency key to the authenticated reporter.
create table if not exists public.report_receipts (
  reporter_id uuid not null references auth.users(id),
  client_id uuid not null,
  ticket_id uuid not null references public.tickets(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (reporter_id, client_id)
);
alter table public.report_receipts enable row level security;
revoke all on table public.report_receipts from public, anon, authenticated;

-- Legacy tickets have receipts for original reports only. Historical merged
-- request IDs were never persisted, so they cannot be backfilled.
insert into public.report_receipts (reporter_id, client_id, ticket_id)
select reporter_id, client_id, id from public.tickets
where client_id is not null
on conflict (reporter_id, client_id) do nothing;

-- Retain the tickets.client_id column, but scope uniqueness to the reporter.
drop index if exists public.tickets_client_id_uidx;
create unique index if not exists tickets_reporter_client_id_uidx
  on public.tickets (reporter_id, client_id) where client_id is not null;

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

  -- A separate two-key lock serializes retries even if their category changes.
  if v_client_id is not null then
    perform pg_advisory_xact_lock(
      hashtext('wardwatch:report_receipt'),
      hashtext(v_reporter_id::text || ':' || v_client_id::text)
    );
    select r.ticket_id into existing_id
      from public.report_receipts r
      where r.reporter_id = v_reporter_id and r.client_id = v_client_id;
    if found then
      return (select to_jsonb(t) from public.tickets t where t.id = existing_id);
    end if;
  end if;

  -- Serialize distinct submissions in the same category. Use the spatial
  -- index and lock the matched ticket against concurrent status changes.
  perform pg_advisory_xact_lock(hashtext('wardwatch:submit_report:' || v_category));
  select t.id into existing_id
    from public.tickets t
    where t.category = v_category and t.status = 'open'
      and st_dwithin(t.location,
        ST_SetSRID(ST_MakePoint(v_lon, v_lat), 4326)::geography, 15)
    order by t.created_at, t.id
    limit 1 for update;

  if found then
    update public.tickets t
      set upvotes = t.upvotes + 1, updated_at = now()
      where t.id = existing_id;
  else
    insert into public.tickets (client_id, reporter_id, category, severity, lat, lon, accuracy, photo_url)
    values (v_client_id, v_reporter_id, v_category, v_severity, v_lat, v_lon, v_accuracy, v_photo_url)
    returning id into existing_id;
  end if;

  if v_client_id is not null then
    insert into public.report_receipts (reporter_id, client_id, ticket_id)
    values (v_reporter_id, v_client_id, existing_id);
  end if;

  return (select to_jsonb(t) from public.tickets t where t.id = existing_id);
end;
$$;

-- RPC access is intended for authenticated clients only. Existing auth/role
-- checks inside the functions still apply.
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

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id for update;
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

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id for update;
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

  select tk.* into t from public.tickets tk where tk.id = v_ticket_id for update;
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

revoke execute on function public.submit_report(text, integer, double precision, double precision, double precision, text, uuid, uuid) from public, anon;
grant execute on function public.submit_report(text, integer, double precision, double precision, double precision, text, uuid, uuid) to authenticated;
revoke execute on function public.close_ticket(uuid, uuid, text, double precision, double precision, double precision, boolean) from public, anon;
grant execute on function public.close_ticket(uuid, uuid, text, double precision, double precision, double precision, boolean) to authenticated;
revoke execute on function public.confirm_fix(uuid) from public, anon;
grant execute on function public.confirm_fix(uuid) to authenticated;
revoke execute on function public.reopen_ticket(uuid) from public, anon;
grant execute on function public.reopen_ticket(uuid) to authenticated;
revoke execute on function public.check_bus_crowd(text, text) from public, anon;
grant execute on function public.check_bus_crowd(text, text) to authenticated;
revoke execute on function public.ticket_priority(uuid) from public, anon;
grant execute on function public.ticket_priority(uuid) to authenticated;

commit;
