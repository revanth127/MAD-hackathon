-- Storage buckets, storage object policies, and realtime publication.
-- Idempotent: safe to re-run.

-- Buckets for ticket photos and proof photos.
insert into storage.buckets (id, name, public)
values
  ('ticket-photos', 'ticket-photos', false),
  ('proof-photos', 'proof-photos', false)
on conflict (id) do nothing;

-- Storage: allow authenticated users to read the app photo buckets.
-- (storage.objects is managed by Supabase; we only ensure the policies exist.)
drop policy if exists storage_objects_select on storage.objects;
create policy storage_objects_select on storage.objects
  for select to authenticated
  using (bucket_id in ('ticket-photos', 'proof-photos'));

-- Realtime publication for live bus check-in updates.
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

-- Grants for the Supabase built-in roles (anon, authenticated, service_role).
grant usage on schema storage to anon, authenticated, service_role;
grant select on all tables in schema storage to anon, authenticated, service_role;

-- Authenticated upload policies (real-mode photo upload; app still uses local paths in mock).
drop policy if exists storage_objects_insert_ticket_photos on storage.objects;
create policy storage_objects_insert_ticket_photos
  on storage.objects
  for insert
  to authenticated
  with check (bucket_id = 'ticket-photos' and owner = auth.uid());

drop policy if exists storage_objects_insert_proof_photos on storage.objects;
create policy storage_objects_insert_proof_photos
  on storage.objects
  for insert
  to authenticated
  with check (bucket_id = 'proof-photos' and owner = auth.uid() and public.is_authority(auth.uid()));
