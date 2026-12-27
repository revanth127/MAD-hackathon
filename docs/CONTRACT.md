# WardWatch Contract

Source of truth for the Supabase schema, RPCs and Dart models. Feature agents read this file before writing code. If this file must change, report back to the lead.

## Categories (single config source)

The exact list (must match `lib/core/config/categories.dart`):

```text
pothole
damaged_road
drainage_sewage
stagnant_water
garbage_mosquito
streetlight
bus_crowding
```

## Dart models (lib/core/models/)

All models are lead-owned. Files: `lib/core/models/ticket.dart`, `proof.dart`, `bus_check_in.dart`.

### Ticket

```dart
class Ticket {
  final String id;            // uuid
  final String reporterId;    // auth.users uuid
  final String category;      // one of the categories above
  final int severity;         // 1..5
  final String? photoUrl;     // storage path, nullable (offline queue may have none yet)
  final double lat;
  final double lon;
  final double accuracy;      // GPS accuracy in meters
  final TicketStatus status;  // open | pending_confirmation | confirmed | rejected
  int upvotes;
  final DateTime createdAt;
  final DateTime updatedAt;
}

enum TicketStatus { open, pending_confirmation, confirmed, rejected }
```

### Proof

```dart
class Proof {
  final String id;
  final String ticketId;
  final String authorityId;
  final String photoUrl;
  final double lat;
  final double lon;
  final double accuracy;
  final DateTime takenAt;
  final bool liveCamera; // must be true: gallery photos are rejected
}
```

### BusCheckIn

```dart
enum BusLevel { low, moderate, overcrowded }

class BusCheckIn {
  final String id;
  final String stopId;
  final String userId;
  final BusLevel level;
  final DateTime createdAt;
  final DateTime expiresAt; // createdAt + 30 min
}
```

## Postgres schema (supabase/migrations/)

Run with the Supabase SQL editor / `supabase db push`. Requires PostGIS extension.

### tickets

```sql
create table public.tickets (
  id uuid primary key default gen_random_uuid(),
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
  updated_at timestamptz not null default now()
);
create index tickets_category_open_idx on public.tickets (category) where status = 'open';
```

### proofs

```sql
create table public.proofs (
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
```

### bus_checkins

```sql
create table public.bus_checkins (
  id uuid primary key default gen_random_uuid(),
  stop_id text not null,
  user_id uuid not null references auth.users(id),
  level text not null check (level in ('low','moderate','overcrowded')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '30 minutes'
);
```

### Row level security

Enable RLS on `tickets`, `proofs`, `bus_checkins`. Policies:
- tickets: select for authenticated; insert for authenticated (reporter = auth.uid()); update for authenticated (owner or authority role); delete not allowed.
- proofs: select for authenticated; insert for authority role only (checked in RPC).
- bus_checkins: select for authenticated; insert for authenticated; expire via `now() > expires_at`.

## RPCs (supabase/migrations/02_rpcs.sql)

### submit_report(category text, severity int, lat double precision, lon double precision, accuracy double precision, photo_url text, reporter_id uuid)

Validates inputs (category in list, severity 1..5, lat/lon in range, accuracy >= 0). Then dedups: find an open ticket with the same category and `ST_Distance(geom, geom, 15) <= 15`. If found, increment `upvotes` on the existing ticket and return the existing ticket. Otherwise insert a new open ticket and return it. This is the atomic merge: same category within 15 m and still open => add upvote and merge.

### close_ticket(ticket_id uuid, authority_id uuid, photo_url text, lat double precision, lon double precision, accuracy double precision)

Rules (all enforced server-side):
- caller is authority (role check on auth.users / a profiles table with role 'authority');
- ticket exists and is open;
- `ST_Distance(ticket, caller) <= 10` (within 10 m of the ticket);
- accuracy <= 50 (reject poor GPS accuracy);
- `photo_url is not null and live_camera is true` (live camera photo only, no gallery).
On success insert into proofs and set ticket status to `pending_confirmation`.

### confirm_fix(ticket_id uuid)

Sets status to `confirmed` if the ticket is `pending_confirmation`.

### reopen_ticket(ticket_id uuid)

Sets status back to `open` (citizen reopens; also usable to reopen a confirmed ticket).

### check_bus_crowd(stop_id text, level text)

Validates level in ('low','moderate','overcrowded'). Inserts a bus_checkin with `expires_at = now() + interval '30 minutes'`. Live updates come from a realtime publication on `bus_checkins`.

### ticket_priority(ticket_id uuid)

Returns an integer priority: base severity + upvotes, plus boost for `stagnant_water` / `garbage_mosquito` when within 200 m of a school or streetlight and at night (local hour >= 22 or < 6).

## Offline queue (client side)

Reports are queued in Hive with a client-generated id (uuid v4). Sync sends the id, so retries do not duplicate. See task "offline sync".
