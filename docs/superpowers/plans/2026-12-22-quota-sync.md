# Quota synchronization implementation plan

**Goal**  
Bring confirmed subscription snapshots from documented desktop interfaces into the existing Android app.

**Architecture**  
A typed adapter registry feeds a Riverpod synchronization controller and a SQLite quota repository. A versioned HTTPS API pairs phones and collectors and transfers only normalized snapshots. The existing Flutter routes, design components, and launcher widget bridge consume repository projections.

**Tech stack**  
Dart, Flutter, Riverpod, sqflite, Android Keystore and background jobs, and Python with SQLite for the reference companion.

## Tasks

- [x] Define the normalized account, bucket and snapshot model in `lib/sync/model.dart`. Verify missing, zero, amount-only, and expired windows.
- [x] Add the mobile store, TLS client, pairing state, retry coordinator, and manual history migration in `lib/sync/`.
- [x] Implement the API and documented Codex and Status Line inputs under `companion/`. Verify one-time pairing, role and owner boundaries, and that only normalized fields leave the collector.
- [x] Expose account selection, sync, offline data, reset state, history, alerts and widget projections through the existing UI. Keep sample data opt-in.
- [x] Pass Dart analysis, Flutter engine tests, companion tests, Flutter bundle compilation and native Kotlin and Android resource compilation.
- [ ] Verify authenticated provider collection, an installable APK with synchronization enabled, and scheduled jobs on the Android device. The local release build failed before APK assembly.

## Review focus

- An exhausted quota remains zero, and an absent quota remains unknown.
- A reset timestamp alone never confirms a reset.
- Retrying transfer never duplicates a historical event.
- A collector transports only explicitly mapped quota fields.
- Disconnecting or changing the companion cannot expose another owner's cached data or tokens.
