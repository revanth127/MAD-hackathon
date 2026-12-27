# Progress

Ordered task checklist (from AGENTS.md). Tick only after flutter analyze + tests pass and the commit exists.

- [x] project setup
- [x] docs/CONTRACT.md
- [x] Supabase backend
- [x] report flow
- [x] dedup
- [x] map
- [ ] Proof-of-Fix
- [ ] bus crowding
- [x] offline sync
- [x] priority engine
- [x] classifier
- [ ] commute mode
- [ ] review

## Needs me

- Supabase project URL + anon key (backend, realtime, storage). Until provided: use labelled MockSupabase.
- TFLite model binary (assets/models/mobilenet.tflite). Until provided: use labelled MockClassifier.
- Android SDK (for `flutter build apk --debug`). Until provided: analyze/test still run on host.

## Notes
- Project root: `/home/revanth/projects/MAD-hackathon/wardwatch-opencode-kit` (folder containing AGENTS.md).
- Flutter SDK installed at `/home/revanth/flutter/flutter` (not on PATH by default; prefix commands with `export PATH=/home/revanth/flutter/flutter/bin:$PATH`).
- This environment's Flutter deprecates `package:flutter/material.dart`; use `package:material_ui/material_ui.dart` instead.
