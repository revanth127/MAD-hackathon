# Progress

Ordered task checklist (from AGENTS.md). Tick only after flutter analyze + tests pass and the commit exists.

- [x] project setup
- [x] docs/CONTRACT.md
- [x] Supabase backend
- [x] report flow
- [x] dedup
- [x] map
- [x] Proof-of-Fix
- [x] bus crowding
- [x] offline sync
- [x] priority engine
- [x] classifier
- [x] commute mode
- [x] review

## Needs me

- Supabase project URL + anon key (backend, realtime, storage). Until provided: use labelled MockSupabase.
- TFLite model binary (assets/models/mobilenet.tflite). Until provided: use labelled MockClassifier.
- Android SDK (for `flutter build apk --debug`). Until provided: analyze/test still run on host.

## Notes
- Project root: `/home/revanth/projects/MAD-hackathon/wardwatch-opencode-kit` (folder containing AGENTS.md).
- Flutter SDK installed at `/home/revanth/flutter/flutter` (not on PATH by default; prefix commands with `export PATH=/home/revanth/flutter/flutter/bin:$PATH`).
- This environment's Flutter deprecates `package:flutter/material.dart`; use `package:material_ui/material_ui.dart` instead.

## Review fixes applied
- Made `WardWatchSupabase.instance` a singleton so mock state is shared across screens (fixes lost-state demo bug).
- Added client-generated `clientId` to submit flow + offline queue; SQL `submit_report` now accepts optional `client_id` for idempotent retries and binds reporter to auth.uid() when present.
- `close_ticket` SQL now requires `live_camera=true` and binds authority to auth.uid() when present; client passes `liveCamera`.
- Mock backend enforces basic distance/accuracy/live-camera checks and does 15m same-category open-ticket dedup merge.
- Real `getTicketPriority` handles scalar or map RPC return.
- Added storage INSERT RLS policies for ticket/proof photo buckets (real mode still needs upload wiring).
- Report submit now surfaces the error message before queueing offline.

## Remaining known gaps (not fully solvable without keys/SDK)
- No real Supabase Auth/session; reporter/authority IDs are labelled mocks (`mock-reporter`, `mock-authority`).
- Photos are stored as local paths; real Storage upload wiring not implemented (needs Supabase keys + bucket upload code).
- Bus crowding uses polling fallback; Realtime subscription needs Supabase keys/session.
- TFLite model binary not bundled; `MockClassifier` is used (labelled).
- `flutter build apk --debug` cannot run here (no Android SDK / ANDROID_HOME). 
- Map heatmap is a simple intensity-circle approximation; ward boundaries not modelled (no ward dataset).
