# Letshego Field Sales: the architecture and patterns, as built (Dec 2026)

**For the AI agent starting a field app like it** (an Android app for people in the field, a web dashboard for the
office, one API). This is the shape Letshego ended with on 16 Dec 2026 (app 1.1.0 (17)), after three weeks of phone
tests. Copy the shape; the details and the reasons are in the notes linked from each part. The mistakes that led
here: [offline-field-app-lessons-letshego.md](offline-field-app-lessons-letshego.md),
[offline-first-data-flow-drift.md](offline-first-data-flow-drift.md); how the bugs were found:
[../ai-agents/how-the-user-finds-bugs.md](../ai-agents/how-the-user-finds-bugs.md).

## 1. Three apps, one API

| Part | Stack | Its job |
| --- | --- | --- |
| API | Laravel 13, PHP 8.4, Sanctum tokens, Reverb, Spatie permission / activitylog / query-builder, Pest, Larastan 5 | The boundary: every rule, every permission, every scope is checked here |
| Web dashboard | Next.js 16 (App Router), React 19, TanStack Query, PrimeReact 10, Leaflet | Branch managers and head office; **runs the whole process too** (every field step has a web form), so the API is proven before the app needs it |
| Field app | Flutter, provider + get_it, Drift (encrypted), `http`, flutter_map, Firebase (FCM, App Check) | Sales agents and relationship officers, on bad networks |

Rules that hold across all three: ULID keys, times in UTC (a "day" in the business zone), phones as digits with the
country code, money as whole UGX, a client's stage **read from facts, never stored**, every write in the audit trail.
Build guide for the app's developer: the workspace's `docs/flutter-app-guide.md` (copied with a date into the API
repo's `docs/mobile-app/`, since he cannot read the workspace).

## 2. The app's data: one encrypted database per person

- **Drift**, every table declared in `lib/data/local/tables/*.drift` (one file per area: clients, field work,
  places, the app's own), on a background isolate with WAL and a read pool, so reads never queue behind writes.
- **One file per person** (`letshego_<user id>.sqlite`), encrypted with SQLite3MultipleCiphers, the key in secure
  storage. Who is signed in lives next to the token, so start-up opens the right file first. Shared phones work
  because nobody reads another person's file.
- The old sqflite file was read once at the first start of the Drift build, copied, checked and deleted
  (`lib/data/legacy/`). sqflite is gone.
- Controllers keep plain SQL through `lib/data/local/sql.dart` (Drift custom statements that name their tables, so
  watched queries re-run).

How to encrypt and move a file: [encrypting-the-device-database.md](encrypting-the-device-database.md),
[offline-first-data-flow-drift.md](offline-first-data-flow-drift.md).

## 3. The data flow (the rule that fixed the flicker)

1. **The phone's database is the one source of truth.** Screens draw from it, never from the network.
2. **The opener reads, then pushes the page with what it shows.** A record: `ClientRecordRepository.load` (the
   client, lead, KYC, visits, applications, History as kept) then `VisitWorkspaceScreen.open`. A list:
   `ProspectsListScreen.open` reads the first page and the header's counts, `LocalPagedList(initial: ...)` draws
   them in the first frame. A number not yet read is null (drawn as nothing), never 0.
3. **The page stays current through a watch** on the tables it reads (Drift's change notices), comparing rows so a
   write to another client is ignored.
4. **The network belongs to sync**, not to screens:
   - the **outbox**: every offline write is a row with `sync_status`, `client_ref`, `server_id`, `failed_error`;
     `SyncManager` sends them in dependency order (a client before its lead, a check-in before its KYC);
   - **`PullChanges`**: brings what changed on the server since the last pass, on opening a list (at most every two
     minutes), on pull to refresh, on the network coming back, on a push;
   - **Reverb hints**: the server broadcasts `records.changed` (never the data) to the person's private channel; the
     app pulls on it. A signature for an old socket is dropped, a refusal reconnects at most three times
     ([realtime-reverb-from-flutter.md](realtime-reverb-from-flutter.md)).
5. **What the server computes** (a client's History, approval rounds, photos) is kept on the phone and drawn at once;
   the server is asked quietly and the copy swapped only on a difference. A History built on the phone (when the
   server's was never kept) is not drawn online: the server's is fetched as the record opens and waited for up to
   3 s; offline the built one shows with a note (`PhoneTimeline.fromServer`). Photos seen once stay in memory for the
   session only (`PhotoMemory`).
6. **A skeleton only after 200 ms**; a spinner only while a send runs, never at a list's foot when idle.

## 4. The app's code layout

| Folder | Holds |
| --- | --- |
| `lib/data/local/` | the Drift database, tables, the SQL adapter |
| `lib/data/controllers/` | one class per table: SQL reads and writes, paging (`page(query, offset, limit)`) |
| `lib/data/repositories/` | aggregates read together and watched: `ClientRecordRepository`, `PlanRecordRepository` |
| `lib/api_controllers/` | static `http` calls per area, mirroring the web's services |
| `lib/providers/` | `ChangeNotifier`s that own a kind of data and its outbox, `SyncManager` |
| `lib/services/abstractions/` + `implementations/` | every third-party package behind an interface (location, camera, biometrics, push, secure storage, connectivity), registered in get_it, so tests swap them |
| `lib/screens/`, `lib/widgets/` | screens with `static open(...)` openers; shared widgets (`LocalPagedList`, `StageChip`, `AppMap`) |
| `env/*.json` | the server address and keys per environment (`--dart-define-from-file`), never in the code |

## 5. Patterns worth copying

- **Offline by classification**, not "fully offline": capture, leads, check-in, KYC, applications work offline and
  send later; sign-in, deciding approvals and edits of someone else's record are online
  ([../ai-agents/offline-and-online-explaining-to-clients.md](../ai-agents/offline-and-online-explaining-to-clients.md)).
- **Geofenced check-in** (NICE's): within the branch's radius of the lead's saved point; refused with the distance;
  every visit stores its distance; the app's pre-check is advisory, the server decides. After KYC the check-in point
  can still be moved (people move), never the ID or amount; every move is in the History.
- **Signing out never wipes unsent work**: refused with Send now / See and delete; a forced sign-out keeps only the
  unsent rows in that person's own file, named on the sign-in screen.
- **Taps open, never act**: Home and plan rows open the record; Check in is a button there, behind a confirm.
- **Location by a button** (Capture location), never asked for on opening; each refusal says what to do.
- **One fact, one function, one widget**: the stage (`stageOf`, `StageChip`), times shown on the phone's clock,
  amounts as 3M where short.
- **One edit menu per record** (the pencil: Prospect details, Lead details, Check-in point, Delete prospect).
- **A new-device email** at sign-in from an install the API has not seen; sign-in and reset codes **queued**
  (encrypted) so sign-in answers at once.
- **Versions shown** and an update check (`release.json` on R2); one team release key; the build number only goes up.

## 6. Tests

- **Unit and widget tests** per feature with Drift's in-memory database (about 300). Anything containing a map sets
  `AppMap.debugTileProvider`; the skeleton pulse is off in tests.
- **One phone walk-through per role** (sales agent, relationship officer) against the local API, each step waiting
  for a condition, never `pumpAndSettle` (a live app is never still); the test sets its own location, the runner
  grants permissions from the host (`tool/run_integration_test.sh`)
  ([integration-tests-on-a-phone.md](integration-tests-on-a-phone.md)).
- **Web**: Playwright end to end (58 specs) with both apps running and the database seeded; API: Pest (about 290)
  and Larastan level 5 with no baseline.
- **Screen recordings** on the phone for anything that loads: the frames are the proof.

## 7. Releasing

1. Raise `version:` in `pubspec.yaml`. 2. `flutter clean`, `pub get`, then `flutter build apk --release
--dart-define-from-file=env/test.json`, **with nothing else running** (a `flutter test` run during the build rewrote
`GeneratedPluginRegistrant` with the dev-only `integration_test` plugin and broke it). 3. Check the APK: `aapt2 dump
badging` (version code), `apksigner verify --print-certs` (the team key's SHA-256), the server host inside
`lib/arm64-v8a/libapp.so` and no `localhost`. 4. Upload to R2, the APK first and `release.json` last, and check both
from outside ([../cloudflare/r2-publish-app-builds-with-an-agent.md](../cloudflare/r2-publish-app-builds-with-an-agent.md)).
5. `adb install -r` on the test phone. 6. Tracker, shared sheet, docs, decisions, commit and push.

## 8. Where the project keeps it

- Workspace: `CLAUDE.md` (conventions), `WORK-PLAN.md`, `docs/decisions.md`, `docs/flutter-app-guide.md`,
  `.claude/handoffs/`.
- App repo: `CLAUDE.md`, `docs/farouk/2026-12-16-data-flow.md` (the data flow, every screen's state, §7 for the next
  agent), `docs/farouk/2026-12-16-for-marvin-and-his-agent.md` (handover).
- API repo: `docs/README.md` (by topic: field-sales, platform, api-conventions, database), `docs/mobile-app/` (dated
  copies for the app's developer), `docs/deployment/`.
- Every request: the tracker (`changes/2026-11-26 letshego meeting changes/issues.md`) and the team's Google Sheet
  (a tab per month, `LFS-<row>`).
