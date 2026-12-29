# Supabase Setup (WardWatch)

This document describes the manual Supabase setup expected by the WardWatch backend migrations in `supabase/migrations/`.

**Status:** nothing in this setup was tested on a real Supabase project. Validate every step in your own Supabase project before demo/use.

## 1. Create a Supabase project

1. Create a new Supabase project (free tier is fine).
2. In the project dashboard, note:
   - Project URL (`SUPABASE_URL`)
   - Anon/public key (`SUPABASE_ANON_KEY`)
3. Do **not** put the `service_role` key in the Flutter app.

## 2. Run SQL migrations (in order)

Run these files in the Supabase SQL Editor (or via `supabase db push`) in this exact order:

1. `supabase/migrations/01_schema.sql`
2. `supabase/migrations/02_rpcs.sql`
3. `supabase/migrations/03_storage_realtime.sql`
4. `supabase/migrations/04_seed.sql` (optional demo anchor points)

What they create/configure:

- `postgis` extension (required).
- Tables: `profiles`, `tickets`, `proofs`, `bus_checkins`, `schools`, `streetlights`.
- `tickets.client_id` unique idempotency key for offline-sync retries.
- Trigger to keep `tickets.location` (PostGIS geography) in sync with `lat/lon`.
- RPCs: `submit_report`, `close_ticket`, `confirm_fix`, `reopen_ticket`, `check_bus_crowd`, `ticket_priority`.
- RLS policies for app tables and storage object policies for photo buckets.
- Storage buckets: `ticket-photos`, `proof-photos` (private).
- Realtime publication hookup for `public.bus_checkins`.

If a migration fails, fix the error before continuing (later migrations depend on earlier objects).

## 3. Auth setup

The app expects authenticated Supabase users (RPCs enforce `auth.uid()`).

1. In **Authentication > Providers**, enable the sign-in method you plan to use (e.g. Email). For quick demos, Email with confirmations disabled can be convenient (your choice).
2. Create at least:
   - one citizen user (reporter)
   - one authority user (for proof-of-fix)
3. Make sure the users can sign in from the app and that the app passes the real Supabase session/JWT.

## 4. Assign the authority role (server-side)

`close_ticket` and proof-photo uploads require an authority role. The backend checks authority via `public.is_authority(uid)`, which returns true if either:

- `auth.users.raw_app_metadata.role == "authority"`, OR
- a row exists in `public.profiles` with `role = 'authority'`

Pick one method (or use both):

### Option A: auth user metadata (recommended)

In Supabase Dashboard/Auth admin API/SQL, set the authority user's `raw_app_metadata` role to `authority`.

Example SQL (run as a privileged/admin SQL context, not from the app):

```sql
update auth.users
set raw_app_metadata = coalesce(raw_app_metadata, '{}'::jsonb) || '{"role":"authority"}'::jsonb
where id = '<AUTHORITY_USER_UUID>';
```

### Option B: profiles table

Insert a profile row for the authority user:

```sql
insert into public.profiles (id, role)
values ('<AUTHORITY_USER_UUID>', 'authority')
on conflict (id) do update set role = excluded.role;
```

Use the real UUID from `Authentication > Users`.

## 5. Storage (photos)

Migrations create the buckets/policies, but confirm in **Storage**:

- `ticket-photos` bucket exists (private).
- `proof-photos` bucket exists (private).
- Authenticated users can upload/read ticket photos.
- Only authority users can upload proof photos.
- Reads are allowed to authenticated users for both buckets (per policy).

If uploads fail with RLS/policy errors, re-run `03_storage_realtime.sql` and verify the user is authenticated (and authority for proof uploads).

## 6. Realtime (bus check-ins)

`bus_checkins` is the live table for crowd updates.

1. Confirm the table is added to a realtime publication:
   - migration tries `supabase_realtime` (default Supabase publication) when present, and also creates `wardwatch_realtime`.
2. In Supabase Dashboard **Database > Replication / Publications** (or Realtime settings), ensure `public.bus_checkins` is enabled for Realtime.
3. If the app subscribes via Supabase Realtime, make sure it subscribes to the publication/config your project actually uses.

## 7. App configuration

Point the Flutter app at the real project (lead-owned config; do not hardcode secrets beyond the anon key used for client config):

- `SUPABASE_URL=https://<project-ref>.supabase.co`
- `SUPABASE_ANON_KEY=<anon-key>`

The real backend path is used when the app is configured with Supabase credentials (`RealSupabaseBackend`).

## 8. What the RPCs enforce (server-side)

- `submit_report(...)`: validates inputs, binds `reporter_id` to `auth.uid()`, supports `client_id` idempotency (retry-safe), and performs atomic 15m same-category open-ticket dedup/upvote merge.
- `close_ticket(...)`: requires authenticated authority (`authority_id == auth.uid()`), requires `live_camera=true`, requires photo URL, rejects poor GPS accuracy (`accuracy > 50`), requires ticket to be open, requires proof location within 10m of ticket, inserts proof, sets ticket to `pending_confirmation`.
- `confirm_fix(ticket_id)`: requires authenticated reporter (or authority), only from `pending_confirmation` -> `confirmed`.
- `reopen_ticket(ticket_id)`: requires authenticated reporter (or authority), allows reopen from `pending_confirmation` or `confirmed` -> `open`.
- `check_bus_crowd(stop_id, level)`: requires authenticated user, validates level, inserts a check-in that expires in 30 minutes.
- `ticket_priority(ticket_id)`: base severity + upvotes, plus boost for `stagnant_water`/`garbage_mosquito` near a school/streetlight at night (best-effort; depends on DB timezone setting).

## 9. Manual checks to run after setup (not executed here)

These were **not** tested on a real Supabase project. Recommended manual smoke checks:

1. Sign in as citizen and call `submit_report` twice with same `client_id` -> same ticket returned, no duplicate.
2. Submit same category within 15m while open -> upvote/merge (no duplicate ticket).
3. Sign in as authority and call `close_ticket` with `live_camera=true`, valid photo, accuracy <= 50, within 10m -> ticket becomes `pending_confirmation` and proof row exists.
4. Try `close_ticket` as non-authority / bad accuracy / >10m / live_camera false -> should fail.
5. As reporter, `confirm_fix` then `reopen_ticket` -> status transitions work; non-reporter should be rejected.
6. Insert `check_bus_crowd` and confirm Realtime event arrives in the app/subscriber.
7. Upload a ticket photo and a proof photo through the app's storage path and confirm policies allow/deny as expected.

## Notes / known limitations

- "Live camera" is enforced as a server-side boolean + required photo URL; the server cannot prove the image came from a live camera capture. The client must only set `live_camera=true` for real live-camera captures.
- `ticket_priority` night detection uses the database timezone (`current_setting('TimeZone')`), which may be UTC on Supabase; treat this as best-effort unless you configure/localize time handling.
- `profiles`/role management is manual (no admin UI in-app).
- The migrations were written for idempotency where practical, but real-project behavior (permissions, existing publications, storage policies) can vary.

## Report integrity follow-up

After migrations 01–04, run `05_report_integrity.sql` before enabling real users.
It revokes direct civic mutations for client roles, preserves server RPC
signatures, records one receipt per reporter/client UUID for original and
merged reports, and serializes ticket status transitions. The Flutter caller
uses a UUID v4 and preserves it on offline retries.

Run `supabase/tests/report_integrity.sql` in a disposable project as a
privileged SQL user. It rolls back its fixtures. Run `flutter analyze` and
`flutter test` on the Flutter development workstation.

Existing original-ticket IDs are backfilled into receipts. IDs of historical
merged submissions cannot be recovered. Authentication persistence, private
photo references, and verified repair photos remain separate follow-ups.
