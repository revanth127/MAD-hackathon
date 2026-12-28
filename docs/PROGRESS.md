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

## Follow-up tasks (user request)
- [x] Map: real heatmap + ward-wise stats (sample ward data labelled)
- [x] Priority: list by priority + "why ranked" (near-school/night boosts)
- [x] UI: home, ticket details + status history, my reports, loading/empty/error, light+dark themes
- [x] Authority dashboard: filter by status, ward, category
- [x] Transit: several sample stops with crowd status + time since last check-in
- [x] ML: training + TFLite export script in ml_training/ + dataset folder instructions (keep MockClassifier)
- [x] Tests: dedup, priority, proof distance checks, offline sync, crowd expiry

## Web follow-up
- Added Flutter web support (`flutter create --platforms=web .`).
- Web-safe labelled mocks for camera/GPS/sensors on web (kIsWeb guards); MockClassifier kept.
- MockSupabase seeds labelled sample tickets + bus check-ins so map/lists/dashboard aren't empty.
- Verified: `flutter run -d web-server --web-port=8085` compiled and served HTTP 200 (no compile/runtime errors in log). Chrome browser not installed in this environment, but web target builds/runs via web-server.
- `flutter analyze`: No issues found. `flutter test`: 15 tests passed.

## Follow-up notes
- Kept MockSupabase (no keys) and skipped APK build (no Android Studio/SDK) as requested.
- Sample ward/sensitive-point data is clearly labelled SAMPLE in `lib/core/config/sample_wards.dart` and on the UI.
- Priority "why ranked" uses `lib/core/priority.dart` (severity + upvotes + near-school/streetlight night boost).
- Mock backend now records in-memory status history for ticket detail view.
- Added/ran: `flutter analyze` (no issues) and `flutter test` (15 tests passed) after changes.

## ML + backend integration (follow-up)
- ML subagent (owned lib/ml/, ml_training/, assets/models/): datasets NOT downloaded (Cloudflare 403 challenge on data.mendeley.com); no fake data. Prepared scripts + README/licence notes added. `python3 -m py_compile ...` passed; `prepare_dataset.py` ran and exited with missing-data instructions. Training/TFLite export NOT run (no datasets, no tensorflow). TFLiteClassifier added (uncertain on low confidence/missing model/other); MockClassifier kept as labelled fallback. labels.txt/model_card.json added; model.tflite intentionally absent.
- Backend subagent (owned supabase/, docs/SUPABASE_SETUP.md): migrations/RLS/RPCs/storage/realtime reviewed/fixed; SUPABASE_SETUP.md written. Explicitly: nothing tested on a real Supabase project.
- Lead integration: Auth init (anonymous when keys exist), photo upload to Supabase Storage when configured, Realtime bus_checkins stream when configured, classifier wired (Mock on web, Tflite on mobile with uncertain handling); MockSupabase fallback kept when no keys.
- Actually ran: `flutter analyze` (2 info lints in lib/ml), `flutter test` (15 passed), `flutter build apk --debug` (built `build/app/outputs/flutter-apk/app-debug.apk`).
