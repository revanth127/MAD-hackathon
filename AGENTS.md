# WardWatch: unified hyper-local civic issue app

## Goal
Mobile-first app to report, verify and track civic issues in under 10 seconds. 10-day build, demo quality, free tiers only.

## Stack
Flutter (Android first), flutter_map + OpenStreetMap, Supabase (Postgres + PostGIS, Auth, Storage, Realtime), tflite_flutter, Hive for offline queue.

## Categories
pothole, damaged_road, drainage_sewage, stagnant_water, garbage_mosquito, streetlight, bus_crowding.
Keep them in one config file so new ones are easy to add.

## Features
1. Camera report: photo, on-device category + severity (user can correct), GPS + timestamp.
2. Smart dedup: same category within 15 m and still open => add upvote and merge. Do this in a Postgres function with PostGIS, atomically.
3. Priority: base severity + upvotes; boost stagnant water/mosquito near schools and streetlights at night.
4. Proof-of-Fix: authority role closes a ticket only with a live camera photo (no gallery) within 10 m; reject poor GPS accuracy. Status goes to pending_confirmation until a citizen confirms or reopens. Enforce on the server.
5. Bus crowd check-in: Low / Moderate / Overcrowded per stop, expires after 30 min, live updates.
6. Commute mode: accelerometer spikes + GPS speed => *suggested* pothole the user confirms. Lowest priority.
7. Map: category filters, pins, heatmap, ward-wise stats.
8. Offline: queue reports in Hive, sync with a client-generated ID so retries do not duplicate.

## Layout and ownership
- supabase/            -> backend agent
- lib/core/            -> lead only (models, theme, routing, config)
- lib/features/report/ -> reporter agent
- lib/features/map/, lib/features/transit/ -> map agent
- lib/features/authority/ -> proof agent
- lib/features/sensors/, lib/ml/, assets/models/ -> ml agent
- docs/CONTRACT.md     -> lead only (tables, RPCs, Dart models)

## Rules
- Follow docs/CONTRACT.md. If it must change, report back to the lead; do not edit it.
- Only edit folders you own. Only the lead edits pubspec.yaml and the Android manifest.
- Never put the Supabase service_role key in the app. Enable row level security.
- Never fake a feature silently: label mocks clearly (e.g. MockClassifier).
- Run `flutter analyze` and tests before reporting done.
