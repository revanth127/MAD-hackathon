# WardWatch

Mobile-first Flutter app to report, verify, and track civic issues in under 10 seconds (10-day demo build, free tiers). See `AGENTS.md` for the full spec and `docs/CONTRACT.md` for the schema/RPC contract.

## What works

- **Camera report flow** (`lib/features/report/report_screen.dart`): pick/capture a photo, get GPS (lat/lon/accuracy/timestamp), on-device category+severity suggestion (user can correct), submit.
- **Smart dedup (server)** (`supabase/migrations/02_rpcs.sql` `submit_report`): same category within 15 m and still open => upvote + merge (atomic, PostGIS). Client also passes a client-generated `clientId` for idempotent retries.
- **Map** (`lib/features/map/map_screen.dart`): OpenStreetMap tiles, category filter chips, ticket pins, intensity-circle heat overlay, and per-category/open/confirmed stats.
- **Proof-of-Fix** (`lib/features/authority/authority_screen.dart` + `close_ticket` RPC): authority closes a ticket with a live camera photo (no gallery) within 10 m and accuracy <= 50 m; status becomes `pending_confirmation`; citizen can confirm or reopen. Enforced server-side in the RPC (and basic checks in the mock).
- **Bus crowd check-in** (`lib/features/transit/bus_crowd_screen.dart`): Low/Moderate/Overcrowded per stop, 30-min expiry, periodic refresh (Realtime subscription when Supabase is configured).
- **Offline queue** (`lib/features/report/offline_queue.dart`): Hive queue with client-generated ids; sync retries do not duplicate (idempotent by `client_id`).
- **Priority engine**: `ticket_priority` SQL RPC (severity + upvotes + boost for stagnant_water/garbage_mosquito near schools/streetlights at night); mock returns severity+upvotes.
- **Classifier**: `Classifier` interface (`lib/core/classifier.dart`) with `MockClassifier` (`lib/ml/mock_classifier.dart`, labelled mock).
- **Commute mode** (`lib/features/sensors/commute_mode_screen.dart`): accelerometer spike + GPS speed => *suggested* pothole the user confirms (lowest priority).

## What is mocked / labelled

- `MockSupabase` (`lib/core/supabase.dart`): in-memory backend used when Supabase keys are not provided. Labelled mock; shares state across screens.
- `MockClassifier` (`lib/ml/mock_classifier.dart`): deterministic fake category/severity. **No real TFLite model is bundled.**
- Auth/roles: reporter is `mock-reporter`, authority is `mock-authority` (no real Supabase Auth session).
- Photo storage: photo paths are local file paths; real Supabase Storage upload is not wired (SQL buckets/policies exist).
- Bus realtime: polling fallback; real Supabase Realtime needs keys.
- Map "heatmap" is a simple intensity-circle approximation; ward boundaries are not modelled.

## Needs me (you must provide)

1. **Supabase project** (URL + anon key). Create a project, run the SQL migrations in order (`supabase/migrations/01_schema.sql` .. `04_seed.sql`) in the Supabase SQL editor, then run the app with:
   - `--dart-define=SUPABASE_URL=https://<project>.supabase.co`
   - `--dart-define=SUPABASE_ANON_KEY=<anon-key>`
   Do **not** put the `service_role` key in the app (RLS is enabled).
2. **Auth/users**: configure Supabase Auth (anon/email/OTP) so `auth.uid()` exists; create authority users (`profiles.role='authority'` or `auth.users.raw_app_metadata.role='authority'`).
3. **TFLite model**: place a model at `assets/models/mobilenet.tflite` and wire the real classifier (interface is ready). Until then the labelled `MockClassifier` is used.
4. **Android SDK** (to build APK). This environment has no `ANDROID_HOME`; `flutter build apk --debug` fails here for that reason.
5. **Real device / emulator photos**: camera/GPS/accelerometer need a real device or configured emulator.

## Setup & run

Prereqs: Flutter SDK (3.x, Dart 3.10+), Android SDK for APK builds.

```bash
# from the project root
export PATH=/path/to/flutter/bin:$PATH   # if flutter is not on PATH

flutter pub get
flutter analyze
flutter test

# run (mock backend, no keys needed)
flutter run

# run against real Supabase
flutter run \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon-key>

# build debug APK (requires Android SDK / ANDROID_HOME)
flutter build apk --debug
```

## Project layout

- `supabase/` — SQL migrations, RPCs, RLS, storage buckets, seed (backend).
- `lib/core/` — models, theme, routing, config, Supabase access (lead-owned).
- `lib/features/report/` — camera report flow + Hive offline queue.
- `lib/features/map/` — map, filters, heat overlay, stats.
- `lib/features/transit/` — bus crowd check-in.
- `lib/features/authority/` — Proof-of-Fix + citizen confirmation.
- `lib/features/sensors/` + `lib/ml/` — commute mode + classifier interface/mock.
- `docs/CONTRACT.md` — schema/RPC/model contract.
- `docs/PROGRESS.md` — task checklist and notes.

## Notes

- This environment's Flutter deprecates `package:flutter/material.dart`; the code imports `package:material_ui/material_ui.dart` (the bundled Material package).
- Run `flutter analyze` and `flutter test` before reporting changes done.
