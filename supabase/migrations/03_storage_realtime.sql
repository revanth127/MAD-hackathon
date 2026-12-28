-- Storage buckets, storage object policies, and realtime publication.
-- Idempotent: safe to re-run.
-- Nothing here was tested on a real Supabase project.

-- Buckets for ticket photos and proof photos (private; accessed by authenticated users).
insert into storage.buckets (id, name, public)
values
  ('ticket-photos', 'ticket-photos', false),
  ('proof-photos', 'proof-photos', false)
on conflict (id) do nothing;

-- Storage: allow authenticated users to read the app photo buckets.
drop policy if exists storage_objects_select on storage.objects;
create policy storage_objects_select on storage.objects
  for select to authenticated
  using (bucket_id in ('ticket-photos', 'proof-photos'));

-- Authenticated upload policies (real-mode photo upload; app may use local paths in mock).
drop policy if exists storage_objects_insert_ticket_photos on storage.objects;
create policy storage_objects_insert_ticket_photos
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'ticket-photos'
    and owner = auth.uid()
  );

drop policy if exists storage_objects_insert_proof_photos on storage.objects;
create policy storage_objects_insert_proof_photos
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'proof-photos'
    and owner = auth.uid()
    and public.is_authority(auth.uid())
  );

-- Allow users to update/delete only their own uploads (optional convenience).
drop policy if exists storage_objects_update_own_photos on storage.objects;
create policy storage_objects_update_own_photos
  on storage.objects
  for update
  to authenticated
  using (bucket_id in ('ticket-photos', 'proof-photos') and owner = auth.uid())
  with check (bucket_id in ('ticket-photos', 'proof-photos') and owner = auth.uid());

drop policy if exists storage_objects_delete_own_photos on storage.objects;
create policy storage_objects_delete_own_photos
  on storage.objects
  for delete
  to authenticated
  using (bucket_id in ('ticket-photos', 'proof-photos') and owner = auth.uid());

-- Grants for the Supabase built-in roles (anon, authenticated, service_role).
grant usage on schema storage to anon, authenticated, service_role;
grant select on storage.buckets to anon, authenticated, service_role;
grant select, insert, update, delete on storage.objects to authenticated, service_role;
grant select on storage.objects to anon;

-- Realtime for live bus check-in updates.
-- Supabase projects usually have a `supabase_realtime` publication; add the
-- table there when present. Also create/maintain a named publication as fallback.
alter table public.bus_checkins replica identity full;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = 'bus_checkins'
    ) then
      alter publication supabase_realtime add table public.bus_checkins;
    end if;
  end if;
end
$$;

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'wardwatch_realtime') then
    create publication wardwatch_realtime;
  end if;
end
$$;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'wardwatch_realtime'
      and schemaname = 'public'
      and tablename = 'bus_checkins'
  ) then
    alter publication wardwatch_realtime add table public.bus_checkins;
  end if;
end
$$;
