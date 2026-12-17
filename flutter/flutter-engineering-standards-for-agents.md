# Flutter engineering standards for AI agents (and the developers driving them)

**For the AI agent working on any of our Flutter apps.** This is the bar. It exists because we have seen what happens
without it: MRDRS (2024 to 2026) grew by trial and error into 52 copy-pasted sync services, permission code pasted
into 72 screens, 4,000-line screen files, analyzer output files committed and credentials handled unsafely on the client ([../ai-agents/mrdrs-lessons.md](../ai-agents/mrdrs-lessons.md)). Letshego's field app was built from a
written guide and did not ( `D:\coding\new wave\letshego\letshego-workspace\docs\flutter-app-guide.md` §0 and §6, the
source of most of these rules). **Don't gamble: look it up, decide once, write it down, test it.**

Read with: [flutter-offline-desktop-and-mobile.md](flutter-offline-desktop-and-mobile.md) (offline, dates, devices,
push, desktop), [../ai-agents/who-i-am-and-how-i-work.md](../ai-agents/who-i-am-and-how-i-work.md), and the app's own
`CLAUDE.md`/`AGENTS.md`.

---

## 1. How to work (the anti-gambling rules)

1. **Facts before code.** Read the code you are changing and what calls it; grep, never guess a table, column, route
   or provider name.
2. **Official docs and current practice before any pattern** (state, navigation, offline queue, pagination, push,
   permissions, a plugin's setup): docs.flutter.dev, dart.dev, the package's README and changelog, firebase.google.com
   /docs; then search for current practice. Write the choice and its sources in the repo's `docs/decisions.md`. Your
   memory of a package is probably a version behind.
3. **Packages from the official tool, at the latest stable version**: `flutter pub add <name>`. Before adding one,
   check pub.dev: publisher, last release, Dart 3 / null safety, pub points, open issues for **your platforms**
   (Windows support is often missing or partial). Hold a version back only with a written reason.
4. **Spike the risky thing first** (a plugin on Windows, a websocket client, background work): a half-day throwaway
   proof on the real platform before building on it.
5. **Root cause, not trial and error.** Reproduce, read the full error and stack, find the line. No "try this, try
   that" commits, no `analyze_output7.txt`. If a fix is a guess, say so and prove it.
6. **One way of doing each thing.** Before writing a new pattern, look for the existing one and use it; if the
   existing one is bad, change it in its one place.
7. **Small steps, each verified**, and the user's rules: own branch, commit and push only when asked, docs with every
   change.

## 2. Structure: feature first, thin screens

```
lib/
  app/        app.dart, router.dart, theme/ (Material 3, ColorScheme.fromSeed, one font, light + dark)
  core/       api/ (one HTTP client, interceptors, ApiError), auth/, config/ (flavour env), db/ (drift),
              sync/ (one engine), time/ (business day helper), permissions/, push/, realtime/, storage/
  features/<feature>/
              data/ (repository: the only place that talks to the API or the database)
              domain/ (models)
              presentation/ (screens, widgets, controllers)
  shared/     widgets used by several features (tables, form sections, empty/error/loading states)
```

- **Screens never call the HTTP client or the database directly**; they call a repository through a controller.
- **No business logic in widgets.** Calculations (a report figure, a BMI, a balance) live in plain Dart classes with
  unit tests.
- **Keep files small**: a screen over ~400 lines is split into widgets; a form is sections, each its own widget. A
  4,000-line file can't be reviewed.
- **The local database too:** tables and DAOs in files per area with drift's modular generation, never one giant
  `database.dart` (build_runner must load the whole file at once to generate it).

## 3. The stack (new apps; check versions on pub.dev at the time)

| Need | Use |
| --- | --- |
| Lints | `very_good_analysis` (or `flutter_lints`), **zero warnings** |
| State | **Riverpod 3** with code generation, `AsyncValue` for every load (Letshego) |
| Navigation | **go_router** (typed routes), redirect on auth state |
| HTTP | **dio** with interceptors: base URL, Bearer token, `Accept`, `X-App-Version`, `X-Socket-ID`, 401 → sign out, errors mapped to one `ApiError` |
| Models | **freezed** + **json_serializable**: no `Map<String, dynamic>` passed around screens |
| Local data | **drift** with DAOs (never sqflite for real data: no reactivity, no encryption, one queued connection; [offline-first-data-flow-drift.md](offline-first-data-flow-drift.md)); indexes on what you filter by; migrations tested; one encrypted file per person; **a page opens with its data** (the opener reads it) and stays current through a watched query; pages never call the network (sync does); what the server computes is kept on the phone and drawn at once, refreshed quietly; **run the checklist at the top of [offline-first-data-flow-drift.md](offline-first-data-flow-drift.md) before saying a screen is instant** |
| Secure storage | `flutter_secure_storage` (tokens only) |
| Config per flavour | `--dart-define-from-file=env/<flavour>.json` (local, test, prod); no URLs or keys in source |
| Realtime | a pure-Dart Reverb client (spike on each platform) |
| Push | `firebase_messaging` on Android/iOS/web; Windows: tray + Reverb + `flutter_local_notifications` |
| Desktop | `window_manager`, `tray_manager`, `launch_at_startup` |
| Tests | `flutter_test`, `mocktail`, `integration_test` (**one walk-through per role, deterministic, hands-off: [integration-tests-on-a-phone.md](integration-tests-on-a-phone.md)**) |

**An app you inherit keeps its state library during a fix-up phase** (do not run Provider and Riverpod side by side
because one screen was easier): new code follows the existing one, in the new folder structure; the switch is planned
as its own step.

## 4. Data, sync and offline

- **One generic sync engine driven by a table registry** (endpoint, table, dependencies, mapper), never one
  copy-pasted service per table.
- The rules in [flutter-offline-desktop-and-mobile.md](flutter-offline-desktop-and-mobile.md) §1 to §4: local store
  + outbox + server, server-clock cursor, tombstones, additive schema changes, ids made on the device (UUID v7), UTC
  on the wire, always a date and time (never a bare date) shown and picked in the user's own time zone (`toLocal()`),
  business days counted on the server, device tokens, no secrets in the build, hashed passwords.
- **Typed columns** (numbers as numbers, instants as `DateTime`), not strings for everything.
- **Money in whole units** (UGX `int`), never `double`.
- **Balances are derived from movements** (stock, payments), never a column edited on several devices.

### 4a. The local database (drift) done right

Measured on a real project (MRDRS, Nov 2026, 16 GB Windows PC): the whole drift database (64 tables, 63 DAOs) in one
9,466-line file regenerated ~108,000 lines in one go: **build_runner held 6.1 GB of RAM, ran 28+ CPU minutes and
never finished**, the PC paged to disk (memory 92%, disk 100%). After splitting by area with modular generation,
the same first full build ran at **2.6 GB and finished in 8.5 minutes**. Later builds regenerate only what depends
on the change: a DAO edit is small, but a **table** edit also regenerates the DAOs and the database that use it (7.5
minutes measured), so batch table changes into one build.

- **One file per area, never one giant `database.dart`:** tables in `lib/data/tables/<area>.dart`, one DAO per file in
  `lib/data/daos/<name>_dao.dart`, barrels (`tables.dart`, `daos.dart`) re-exported by the database file so the rest
  of the app keeps one import.
- **Modular generation** (`build.yaml`: `drift_dev` off, `drift_dev:analyzer` + `drift_dev:modular` on): each file
  gets its own `<file>.drift.dart`; the database `extends $AppDatabase`, a DAO `with $NameDaoMixin` and imports its
  own `.drift.dart`. (https://drift.simonbinder.eu/generation_options/modular/)
- **Migrations are cumulative and tested:** `if (from < N)` for every step (an `if (from == N)` chain silently skips
  steps on a device that jumps versions); use drift's migration tooling (schema snapshots and generated migration
  tests, see drift's "Migrations" docs) so each version upgrade is proven before release.
- **Every foreign key says what happens on delete** (SQLite's default refuses deleting a parent with children, so a
  synced tombstone for a parent cannot be applied on a device holding its children): `ON DELETE CASCADE` for parts
  (bill items → bill), `RESTRICT` written out for references (anything → patient), `SET NULL` only for a disposable
  link with a comment why; a Dart non-null foreign key also says `NOT NULL` in SQL. Health records are deleted softly
  and refused in the screens when they have records, never cascaded away. (Found on a real app: 80 foreign keys,
  none with ON DELETE.)
- **Dates:** every one is a date and time, a `DateTimeColumn` stored as Unix time (keep
  `store_date_time_values_as_text: false`), sent in UTC and shown and picked in the user's own time zone; a date of
  birth is the moment picked, like any other. No fixed-offset helpers or forced zones on the device (the owner, 29 Nov
  2026). Old text dates, where they exist, keep one format until they are moved to instants.
- **Queries live in DAOs**, never in screens; screens call a repository or DAO method.
- **Run build_runner alone** on a modest PC (close browsers), `--low-resources-mode` if memory is short, and
  `dart run build_runner watch` while editing tables so each change is a small incremental build.
- **Keep drift current** (read the changelog before a major); generated code from an old drift can be slower and miss
  fixes.
- **drift's `NativeDatabase(file)` runs SQLite on the UI isolate:** a bulk write (tens of thousands of rows) freezes
  frames and timers, and requests in flight time out (MRDRS: a false "Offline" and tables downloaded twice). Chunk big
  writes (about 2,000 rows, a short pause between), defer one-off seeding until after the first download, parse big
  JSON with `compute`, or move SQLite off the UI isolate with `NativeDatabase.createInBackground`:
  [first-download-with-progress.md](first-download-with-progress.md).
- **Encrypt the device file** when it holds personal data (SQLite3MultipleCiphers through `package:sqlite3` 3.x, a key
  per file in secure storage, plain files converted in place):
  [encrypting-the-device-database.md](encrypting-the-device-database.md).
- **Weighed and rejected for a relational offline app:** plain SQL with hand mapping (no type safety; a rewrite of every
  DAO), Isar and Hive (not relational, original maintainers left; community forks only), ObjectBox (not SQL), Realm
  (its sync service deprecated). PowerSync (with drift) is worth a look when choosing a sync service. (From knowledge
  as of Nov 2026; verify online before choosing.)

## 5. Permissions, errors, forms

- **One permission service** (`can('record-payment')`), loaded at sign-in and on sync; screens ask it. Never paste
  permission-loading code into screens.
- **Errors:** the server's per-field reason shown on the field (422); network failure says what will happen ("Saved on
  this computer, will send when online"); never swallow an exception, never `print` as error handling (use a logger).
- **Sync retries by status:** resend only on no network, a timeout or a 5xx; a 422 is final (show it under "Needs
  attention", move on to the next item). That only works if the API answers refusals with 422: check it does. An
  automatic action (auto check-out) never skips the "send the visit's work first" step, and a gate fails closed when
  the reachability probe fails. Why: [../ai-agents/nice-lessons.md](../ai-agents/nice-lessons.md) (a refused order
  resent for weeks, 09/12/2026).
- **Forms:** numbered sections, shape checks on the device, rules on the server, confirm before writing, keep what was
  typed on failure, dates with Today and Clear, 12-hour times.
- **One bad synced record must never break a screen.** A list draws records that came from other devices and the
  server, so read every field as if it could be missing or malformed: never `int.parse(x!)` or `int.parse(x ?? '0')`
  (the second still throws on `''`). Use one safe reader (`intOf` / `doubleOf`: blank or malformed becomes the
  fallback) and show "Not set" where the value matters. A throw inside a table's row builder greys out the WHOLE list in
  a release build, on every device that synced the record (MRDRS, 17/12/2026: a position saved without a number).
  The form that writes the value validates it as required; a value whose absence means something (a birth weight) is
  never defaulted into a figure. Before a release, grep for `\.parse\([^)]*!\)` and `\.parse\([^)]*\?\?` in screens.

## 6. Screens that look professional

- One theme, one app shell, the same table/form/dialog widgets everywhere (`shared/`).
- **Desktop-first where desks work**: data tables, list and detail side by side, 2 to 3 column forms from 1280 px,
  keyboard friendly; phone: one column, bottom tabs, big touch targets.
- Every list: paging (or infinite scroll on phones), search (debounced), empty / loading (shaped skeleton) / error /
  "no more" states. Never an endless spinner.
- Check with screenshots at 1536×745 and 1920×1080, light and dark, with realistic data, and on a phone.

### 6a. Theme lessons from a real restyle (Nov 2026)

- **`ColorScheme.fromSeed` makes pastels by default** (`DynamicSchemeVariant.tonalSpot`). The client said the app
  "looks like paper, pale". Use `dynamicSchemeVariant: DynamicSchemeVariant.fidelity` to keep the seed as the
  primary, and set `primary` / `onPrimary` yourself for dark mode if the generated one is too dull.
- **Find the colour helper everyone calls.** An old app had `ThemeColors.accentColor(context)` returning
  `Colors.blue` in 2,000+ places. Making that one function return `Theme.of(context).colorScheme.primary` restyled
  most screens at once. Grep for it before touching screens one by one.
- **Dark mode dies on hard-coded colours.** Count them first (`fillColor: Colors.white`, `TextStyle(color:
  Colors.black)`, `Colors.blue`...). Remove field fills (the theme's `inputDecorationTheme` fills), replace black
  text with an empty `TextStyle()`, and map old blues to one const accent. Do it with a script, then
  `flutter analyze` and a diff of warnings against a saved baseline.
- **After changing the app bar colour, look for white icons.** A sync button drawn `Colors.white` on a white app bar
  was invisible for days.
- **A shell with a nested Navigator: decide where Back belongs.** Pages opened from the sidebar are top level, so the
  app bar shows no Back (`automaticallyImplyLeading: false` when the route's name is a section id). Only detail
  pages get Back. Keep the drawer button on narrow screens.
- **Desktop users expect to select text and open photos.** Wrap the content area in `SelectionArea`; give photos one
  shared full-screen viewer (`InteractiveViewer`, Save as..., Esc to close).
- **`Image.memory` in a list flickers** when a stream re-emits rows (a new byte list each time means a new decode).
  `gaplessPlayback: true` plus a thumbnail `cacheWidth` stop it.
- **Register every new asset in `pubspec.yaml`.** A widget test that pumps the screen catches a missing one
  ("Unable to load asset"); a hand check on an old build does not.
- **Don't hand-make `Scrollbar(thumbVisibility: true, controller: c)` around a page.** It asserts ("no
  ScrollPosition attached" / "attached to more than one ScrollPosition") whenever its scroll view is not built (an
  empty list) or the controller is shared by two scroll views: a red error that flashes on navigation. On desktop
  the default `ScrollBehavior` already gives every scroll view a scrollbar. One controller, one scroll view.
- **No `onDoubleTap` to open a record.** Inside a `SelectionArea` a double-click also means "select the word", and
  the two gestures fight (it felt slow). Open on one click, and give each row a View action.
- **Draw small brand marks in code** (`CustomPainter`) when the only logo file is a small PNG: scaled down it looks
  faded; drawn, it is sharp at every size. Ask the client for the vector file for icons and installers.
- **Scripted edits across many files: start from a clean git tree, and make the script all-or-nothing.** A brace-matching script that crashed halfway had already saved the files before the crash, one of them with a 200-line cut (its parser misread a raw string `r'\'`). Parse raw strings and comments, write nothing until every file parsed, then check `git diff --numstat` for deletions out of proportion before building.
- **A global `SelectionArea` around the app gives every label the text cursor** (Text inside a selection area wraps itself in a text-cursor MouseRegion, button labels and links included): clickable things stop showing the hand. Make data selectable where it is shown (table cells, record values) and wrap links in `SelectionContainer.disabled`.
- **Check your own screens before the client does:** an integration test that signs in (account from `--dart-define`, never a file), opens each screen in light and dark and saves PNGs. On desktop the root layer is in physical pixels: capture `Offset.zero & view.flutterView.physicalSize`, or the picture is cropped on a scaled display. The app syncs every few seconds, so never `pumpAndSettle`: wait for a condition per step ([integration-tests-on-a-phone.md](integration-tests-on-a-phone.md)).
- **Wrapped card rows: round widths down** (`floorToDouble`) and choose columns that divide the cards (4, else 2), or the last card sits alone on a row.
- **A desktop app draws its own window frame with `window_manager`** (title bar hidden, our minimise / maximise / close, drag areas on the sidebar header and top bars, opened centred). Switch the frame on only after `windowManager.ensureInitialized()` ran, or every widget test fails with MissingPluginException.
- **Filters are dropdowns that show their value**, never a button opening a dialog of choices; and check what the old dialog assigned: one assigned the choice to a local that shadowed the screen's field, so the filter never applied.
- **Prepending an import to a file? Mind the byte-order mark:** Dart files saved with a BOM break ("Illegal character 65279") when text goes in front of it. Insert after the BOM, or strip stray BOMs after scripted edits.
- **Before a new version reaches PCs that ran an old one, test the upgrade on real old databases.** Drift `if (from == N)` steps skip steps for a device several versions behind; `from <= N` breaks too when old steps rebuild tables with today's columns. Use step-by-step migrations with schema snapshots.
- **A shell with a nested Navigator: open dialogs in it** (`showDialog(useRootNavigator: false, ...)`). A dialog on
  the root navigator sits above the shell, and the old habit `Navigator.pop(context); Navigator.pushReplacement(
  context, Page())` inside it then **replaced the whole shell** (sidebar, window buttons) with a bare page. Keep a
  root `NavigatorObserver` that moves any stray unnamed page into the content navigator as a safety net.
- **`DropdownButtonFormField(style: const TextStyle())` paints its items and value white.** An empty style replaces
  the theme's text style there (unlike `TextField`, which merges it). Hundreds of old fields had it; remove it from
  dropdowns only.
- **Retrofit old forms in one shared place, not form by form:** a `FormColumn` drop-in for the form's `Column` that
  puts consecutive fields two per row, drops the old `SizedBox` spacers, puts the submit button bottom right with
  Cancel at the same height, and leaves the column alone when it holds `Expanded` / `Spacer` children (an
  `Expanded` must sit directly in a `Column`). Dialog forms that drew a whole `Scaffold` + `AppBar` become a header +
  body (no back arrow beside the X, no full-height empty dialog).
- **Test forms by typing into them** (see `ai-agents/look-at-your-own-screens.md`): an `integration_test` that fills
  every field the way a clerk would, in every shape (all fields, required only, with and without a photo, a flag
  ticked), saves, edits, pages the list, and prints every form that refused with the field errors on screen. The
  first run found five crashes and a duplicate-number bug that no screenshot showed. Give pickers a seam
  (`PhotoPicker.debugOverride`): a test cannot drive the OS file dialog.
- **Human numbers on offline devices:** house style (prefix + month + year + serial, month in the business
  timezone), plus a **short device code** from the server at enrolment (A, B, C..., never reused), and a
  per-device counter that only moves up. Each device writes only its own series, so two offline devices cannot
  collide, and a deleted record's number is never reissued. Never a random digit (five possibilities a day repeat
  within hours).
- **Scripting edits on Windows:** Python's text mode turns LF into CRLF on write (`newline=''` keeps the file's
  endings), and a formatter run over the whole tree (`pint app`) rewrites files you never touched: run it on your
  files only.
- **Big reference lists (places, drugs, diagnoses) belong in the local database, not read from JSON on use.** One
  app parsed a 20 MB village file on every key press and 3.6 MB of other place files each time the patient form
  opened. Load the bundled list once into an indexed table (JSON parsed in `compute`, batched inserts), search it
  15 rows at a time, and sync only what the site adds. Index any column a timer query reads (`tag` for "anything to
  send?"), or a 2-second sync check scans the whole table.
- **`getSingle()` throws when there is no row:** use `getSingleOrNull()` for anything optional (an insurance payment,
  a setting), and remember `SUM()` of no rows is `NULL` (return `?? 0`). Both crashed a bill page for ordinary
  patients; only typing real records through the forms showed it.
- **A page that loads its subject in `initState` must not read it with `!` in `build`:** the first frame comes
  before the load, and the user sees a red error flash for a moment.
- **Widget tests with drift:** a screen that writes to the database in `initState` never finishes under the test's
  fake clock. Pump it inside `tester.runAsync`, use `AppDatabase.forTesting(NativeDatabase.memory())`, set a
  desktop `tester.view.physicalSize`, and focus fields with `tester.showKeyboard` (a `tap` outside the 800×600
  default window silently misses).

## 7. Quality gate (before every commit)

```
dart format .
flutter analyze            # zero warnings
flutter test
```

Plus the changed flow by hand on the real target (Windows build, Android device) against the local API. Unit tests
for logic (business day, permissions, sync conflicts, report figures), widget tests for screen states, an integration
test for the main flow. Release builds obfuscated (`--obfuscate --split-debug-info`). CI runs analyze + test + a build.

## 7a. A new Flutter version can break old packages (and the analyzer won't tell you)

On Flutter 3.50, `IconData` became a `final` class, so `font_awesome_flutter` 10.x (which extends it) stopped
compiling: **the whole app would not build**, yet `flutter analyze` showed nothing, because it does not report errors
inside packages. Only `flutter test` or a build caught it. The fix was `font_awesome_flutter` 11 (`FaIcon` instead of
`Icon` for Font Awesome icons; 18 places). Rules:

- After any Flutter upgrade (or a fresh SDK install on a project last built on an older one), **build for each target
  and run `flutter test`**, not only `flutter analyze`.
- Read a package's breaking changes before a major bump, and search for the old usage across lines (a pattern split
  over two lines escapes a one-line grep).

Every build error seen so far, with its fix: [flutter-build-troubleshooting.md](flutter-build-troubleshooting.md).

## 8. Repo hygiene

- `.gitignore` covers `build/`, `.dart_tool/`, `*.sqlite`, `*.db`, analyzer/test output files, keystores, `env/*.json`
  with secrets. **Never commit a database file** (it may hold real data) or a signing key.
- A `CLAUDE.md` + `AGENTS.md` at the root (what the app is, stack and versions, branch rule, commands, conventions, where
  the docs are), `docs/*.md` per settled pattern, `docs/decisions.md`, handoffs in `.claude/handoffs/`.
- Old packages upgraded on a schedule, one at a time, reading the changelog, tests green after each.

## 8a. Stepping into a teammate's app (seen on Letshego, 28 Nov 2026)

When I am added to another developer's app repo to help (their agent may be weaker, their habits different), check
these before planning anything. Each one was true of a real app that "worked on the developer's phone":

- **Which branch holds the work?** `main` had only the initial commit; everything was on a branch named after the
  previous developer, with every commit called "letshego". List branches and their last commit (`git log -1
  --format='%an %ci' origin/<b>`); our work goes on our own branch made from theirs, never on theirs.
- **Take a baseline on your Flutter before changing anything** (`pub get`, `analyze`, `test`) and compare with the
  version their CI pins: 2 known test failures became 10 on a newer stable, and `pub get` rewrote the lock file.
- **"X is not working" may mean "X is not there".** "Reverb in the app isn't working well": the app had no Reverb
  client at all. "Push not working on iPhone": no `GoogleService-Info.plist`. Grep for the package before debugging.
- **Addresses in the code:** a `config.dart` hard-coding the test server for dev and staging, with an `env/` folder
  that held only three keys. Move every address to the flavour's env file.
- **"Offline" claimed, half built:** writes queued in an outbox, but nothing downloaded the person's work, and the
  notes said "sync client-side only". Ask what was meant and classify each task
  ([../ai-agents/offline-and-online-explaining-to-clients.md](../ai-agents/offline-and-online-explaining-to-clients.md)).
- **Two lists of the same client's changes can disagree** (the teammate's sheet asked for fields to become mandatory
  that the client wanted optional). The owner's notes from the meeting decide; map the teammate's ids to one tracker.
- **Leave the teammate's agent a written working agreement** in their repo (branch and commit rules, env files,
  architecture direction, the quality gate, who decides): it cannot read our workspace or these notes.

## 9. Anti-patterns seen (do not repeat)

Phone-specific mistakes (status bar, Back with a nested navigator, pickers on touch, squeezed dialogs and
steppers, a date parsed in `onSaved`) and their fixes: [flutter-phones-dialogs-navigation-lessons.md](flutter-phones-dialogs-navigation-lessons.md).


| Seen | Instead |
| --- | --- |
| 52 copy-pasted sync services, 72 screens each loading permissions | one engine from a registry; one permission service |
| 4,000 to 19,000-line screen files mixing UI, queries and report maths | features, repositories, small widgets, logic in tested classes |
| Everything a `String` (weight, BP, dates) | typed columns and models |
| `int.parse(record.field!)` in a list's row builder (one record saved blank greyed the page for every device) | one safe reader (`intOf`), "Not set" on screen, the field required in its form |
| Credentials handled unsafely on the client | bcrypt hashes; third-party credentials held by the server; per-device tokens; flavour config |
| `analyze_output*.txt`, `db.sqlite`, DLLs committed | `.gitignore`; run the tools, don't commit their output |
| Phone layouts stretched on a PC | desktop-first layouts |
| A fixed id shared by every install | per-tenant data from the server |
| Polling every 2 s | push signal + slow safety poll |
| The whole drift database (64 tables, 63 DAOs, ~9,500 lines) in one file: each schema change regenerated ~108,000 lines, using 6 GB of RAM and 20+ minutes on a 16 GB PC | one file per area (`lib/data/tables/`, `lib/data/daos/`) with drift's modular generation, so a change regenerates only its file |
| Fixing by trial and error across many commits | reproduce, root cause, one tested fix |
