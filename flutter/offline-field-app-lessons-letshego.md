# An offline field app on slow networks: what went wrong on Letshego, and the rules (Flutter)

Letshego's field app (Flutter, Android first, Nov 2026) is used by sales agents and officers in villages: slow 2G/3G,
cheap phones, no network for hours, location sometimes off. Each section below is something found **on the phone**
(Galaxy over adb), the cause, and the rule. Read with [first-download-with-progress.md](first-download-with-progress.md)
(MRDRS, the first time we built this) and [flutter-phones-dialogs-navigation-lessons.md](flutter-phones-dialogs-navigation-lessons.md).

**The habit that found most of these:** test the field's bad days on the device, not the happy path in a test:
sign out and sign in again, force-close in the middle of a download, cut the server (`adb reverse --remove tcp:8000`),
airplane mode (`adb shell cmd connectivity airplane-mode enable`), location off, dark mode. Then read `adb logcat`
for `E flutter` before guessing.

## 1. Signing out must not leave an encrypted file without its key

- **Seen:** sign out, sign in again: the first-download screen sat on "Starting..." for ever.
- **Cause:** sign-out cleared secure storage (which holds each person's database key) but left the person's
  encrypted SQLite file. The next sign-in made a new key for the old file: `SqliteException(26): file is not a
  database`, thrown before the screen's `try`, so nothing showed.
- **Rules:** a per-person encrypted file is deleted together with its key (sign-out, forced sign-out). Opening with
  no key deletes any file left there first; opening that fails with code 26 deletes it and starts a new one (it holds
  only what the server can send again; unsent work must live where sign-out cannot wipe it unseen). Every step of a
  gate screen is inside its error handling and says what it is doing ("Opening the phone's storage...").

## 2. One open at a time

- **Seen:** after a force-close at 64% the download began again from 0.
- **Cause:** the app root and the download screen both opened the database at start-up, at the same moment. Each
  saw "no key", each made one, the file was written with one and the other was saved. The next start could not read
  it, threw it away, and downloaded everything again.
- **Rule:** opening the encrypted database is single-flight (a chained future: the second caller waits for the
  first and gets the same open database). Look for this whenever "it starts over" after a restart.

## 3. Download progress people can trust (MRDRS said it first; it was missed again)

A bar alone, or "Starting...", is not progress. Show, and update after every page:

- `64% · 2,049 of 3,206 records` (the server's first probe sends counts per kind);
- `Now: your journey plans, page 3`;
- `1.7 MB received of about 3.0 MB · under a minute left` (size so far is real; the whole and the time are
  estimates from bytes per record and records per second so far, said as "about"); hide the size below 1 KB;
- after a resume, **count what is already stored** for the kind it stopped in, so the bar never jumps back;
- hold **"Ready, 100%"** for under a second before opening the app;
- "Waiting for the internet. It carries on by itself from where it stopped." when the network drops.

## 4. Page size that follows the line

A fixed 200 records a request is safe on 2G and slow on Wi-Fi. Double the next page when one comes back in under 2 s
(up to 1,000), halve it when one takes over 8 s (down to 50). Each page is stored and its cursor saved before the next
is asked, so a cut costs one page. Measured: 3,206 records, 3.6 MB of JSON, done in under a minute on Wi-Fi.

## 5. Maps offline: flutter_map 8 throws its cached tile away when it cannot reach the server

- **Seen:** offline, maps were grey even where they had been opened before.
- **Cause:** flutter_map 8's built-in cache (`BuiltInMapCachingProvider`) treats a tile past its server's freshness
  time as stale and asks again; with no network that request throws and it draws a **transparent** tile, not the copy
  it has (`image_provider.dart`, the `ClientException` branch).
- **Fix:** a small `MapCachingProvider` wrapper: offline, hand back the kept tile as fresh; always keep a tile fresh
  for at least 14 days (fewer re-checks on paid data); store in the app's support folder (the OS may empty its cache
  folder), up to 500 MB. Show "Offline: the map shows places opened before; the pins are all here." Pins and lines
  always draw.
- **Not done, on purpose:** downloading areas ahead. OpenStreetMap's tile policy forbids it (over 250 tiles at zoom 13+
  "for offline or later usage"). Places open online once are kept.

## 6. Never sign out over unsent work

- **Seen:** the person signed out offline; the prospects they had saved were gone (sign-out cleared the database).
- **Rule:** Sign out is refused while anything has not reached the server: "1 not sent yet. Signing out clears this
  phone... Send it first", with **See what is waiting**. The way out of a record the server keeps refusing is a
  **Delete** on that record in Waiting to send (with what can only go with it: a check-in's waiting KYC, a KYC's or an
  application's photos), never a "sign out anyway".

## 7. A record saved offline must open

- **Seen:** a prospect saved offline could not be opened, and the row gave no touch feedback.
- **Cause:** `onTap: id == null ? null : ...` (no server id yet). A null `onTap` also disables the ripple.
- **Rule:** every row opens. A record not sent yet opens its own page (read, correct, delete); the server-only parts
  (history, decisions) say they start once it is sent.

## 8. Correct and delete, offline where it is safe

- People make mistakes: name, phone, email, location on a prospect; ID, amount, place on a lead; the KYC; a loan
  application. Each gets an Edit.
- **Not sent yet:** edited on the phone, offline; it goes as corrected (and a refused one is retried).
- **Already sent:** corrected online (`PUT`), because a blind offline change could undo someone else's on the dashboard.
- **Delete:** not sent yet, off the phone; sent, only a prospect still with nothing pointing at it, by the person who
  captured it (a lead or later is dropped instead, so its history stays). The API checks it, not the app.

## 9. Location only when the person taps, and say what is wrong

- Automatic GPS on a form opening fails silently when location is off or permission refused, and leaves no way to
  clear and capture again.
- **Rule:** a **Capture location** button; then latitude, longitude, `GPS ±16 m · good / fair / weak`, **Capture again**
  and **Clear**. No fix means a reason and its fix: location off, **Turn on location** (opens the phone's settings);
  not allowed, **Allow location** (asks again); blocked for good, **Open app settings**; no fix in 20 s, **Try again**
  outside. Returning from settings tries again by itself. Maps' own "you are here" dot never asks for permission.
  Check-in reads the GPS only when Check in is pressed and refuses with the same reasons.
- `geolocator`: `isLocationServiceEnabled`, `checkPermission`/`requestPermission` (`denied` vs `deniedForever`),
  `openLocationSettings`, `openAppSettings`.

## 10. History offline

The History tab read only the server. Keep each page read (a phone table, page 1 replacing the rest) and show it
offline with a note; a client never opened online gets a history built from the records on the phone (captured, lead,
visits, KYC, applications), marked "Not sent yet" where so.

## 11. Dark mode: no big bright surfaces

The yellow hero card glared in a dark room. On dark screens use a deep tone of the brand colour with the bright
colour for words and accents (Material's dark theme guidance). Check every screen in both modes on the phone.

## 12. Touch feedback and empty space

- An InkWell ripple on a white card is nearly invisible and a quick tap navigates before it shows. Add React
  Native's TouchableOpacity: dim to 70% and shrink slightly while pressed, through a `Listener` (it never takes the
  tap), with a 70 ms delay and a cancel on movement so scrolling does not flash rows, and a minimum visible time.
  Put it in the shared list's item builder so every list gets it.
- Empty and finished states get a small raised illustration drawn in code (no image to download), springing in once:
  **never an endless animation** (battery on cheap phones, and `pumpAndSettle` never settles in widget tests).
- Long lists get a **back to the top** button after about a screen and a half; above the tab bar on a tab, lower on a
  pushed screen.

## 13. Tests that hang

`pumpAndSettle` timed out after a provider began writing a page to sqflite inside a widget test (the real-DB-in-
`flutter_test` hazard). A cache write the screen does not need should not be awaited by it (`unawaited(...)` with its
own error handler): faster on the phone too.

## 14. App versions (as MRDRS), and retiring an old build

- The version lives in `pubspec.yaml` (`1.0.3+7`) and is bumped for every build handed out.
- Flutter 3.x passes it into every build as `FLUTTER_BUILD_NAME` / `FLUTTER_BUILD_NUMBER` (`flutter_tools`
  `flutter_command.dart`), so `String.fromEnvironment` reads it: **no `package_info_plus` needed** (MRDRS used the
  package; both read the same values).
- Show it on sign-in and in the profile; send `X-App-Version` / `X-App-Platform` on every call through one shared
  client; the API records it at sign-in (support sees who runs what).
- Retire builds with a **hard minimum** (the API answers 426 Upgrade Required, the app shows one "Update the app"
  dialog, unsent work stays) and nudge with a **soft latest** (returned by the status call, a line in the profile):
  Firebase Remote Config's `minimum_version` pattern, Clerk's minimum app version. Compare the version name only.

## 15. A record page reads one person, not whole tables

The client page read the clients, leads and visits tables in full to find one person; with years of data the loan
request appeared seconds late. Read one person's rows by indexed column, all at once (`Future.wait`), and list what
belongs to them (their loans, their visits) from the database for that person, never from a list page in memory.

## 16. A check-in that looks accepted, then is refused

The app saved the check-in, showed the visit in progress, and only then asked the server, which refused it (7.9 km
from the lead's place, 50 m allowed); the officer had already checked out. Online, let the server answer **before**
showing the visit; offline, refuse at once what the phone can already judge (the lead's point and ring are on it).
A refused check-in must also drop anything queued on it (its check-out), or it waits to be sent for ever.

## 17. Flaky widget tests with sqflite: the lock-warning timer

"A Timer is still pending even after the widget tree was disposed" in 1 full run of 2, never alone: sqflite starts a
10 s `lockWarningDuration` timeout for every query until it gets the lock; on a widget test's fake clock a query still
waiting at the end leaves it pending. Whether one is waiting depends on machine load. Fix the cause: in the test
setup `sqflite_utils.lockWarningCallback = null` (`package:sqflite/utils/utils.dart`; the public
`setLockWarningInfo` cannot switch it off). A probe query inside `tester.runAsync` is **not** a fix: opening the
database waits on the fake clock and the run hangs ("Reentrant call to runAsync"). And a test that waits a fixed
200 ms for real I/O is a coin toss: await the work's own future. Prove a flake fixed with several full runs in a row,
not one.

## 18. No false states on the first frames

Home said "All leads done" for two seconds, then "Next: Florence Nambi": it worked Next out from leads, applications
and visits that were still empty, and it waited for a network call before reading the leads from the phone.
Professional apps never show "nothing" before they know: read the phone first, all at once (milliseconds), mark the
screen ready, show a skeleton until then; refresh from the server after, in place. A provider's `isLoading` is not
enough when the first cache read has not run yet: keep a `loadedOnce`.

## 19. Background work is silent; sync on events, not on every resume

A "Syncing…" strip on every return to the app felt broken next to WhatsApp. Send and fetch silently (a small dot
says records wait), show a strip only offline or for something the person must fix, re-ask the server on resume only
after a quiet period, and fetch at once when there is news: a push message, the network coming back, pull to refresh.
Live updates over a socket (Reverb) are the next step.

## 20. A splash intro that runs unseen

A Flutter intro on the first frame finished in 263 ms instead of 950 ms: after a held first frame the frame clock
jumps, so an animation started then skips ahead. Start it two `endOfFrame`s after `waitUntilFirstFrameRasterized`.
Register Android 12's `setOnExitAnimationListener { it.remove() }` **before** `super.onCreate` (after it, the system
launch screen stayed over the intro). Match the first Flutter frame to the system launch screen (colour, the mark's
size and place). Judge it on a profile build: a debug build cold-starts in ~7 s and hides it all. Bundled Google Fonts
only: asking for a weight not in the assets throws at runtime.

## 21. Offline CRUD: three bugs only a phone showed (30 Nov 2026)

- **Tap-to-expand text inside a row steals the row's tap** whenever the text is cut off. The record's long name,
  shortened by a "waiting" icon, expanded instead of opening, so "a prospect made offline will not open". Inside
  anything tappable, text is a plain ellipsis; the record page shows it in full.
- **No connection is not a failure.** Marking every caught send error `failed` painted a red mark on a record whose
  only fault was a server out of reach. Classify: no connection, timeout, 401, 408, 429, 5xx stay `pending`; only a
  4xx with the server's reason is `failed`. Test the exact case (`thenThrow(SocketException(...))`).
- **Chains of offline records need a local link.** A lead addressed its client by server id, so a prospect made
  offline could not become a lead. Keep the parent's local ref (`prospect_ref`), resolve it at send time, drain the
  parent first, and cascade deletes through the same ref.

## 22. A list that re-reads on every notification never finishes loading

Measured with a stopwatch print around the page query: a start-up sync's notifications asked for 25 re-reads in
6 s; each new read bumped a generation counter that discarded the previous read's result, and the reads queued on
the one sqflite connection (1-2 s each). The skeleton stayed ~4 s over a 50 ms query. Fix: single-flight reads; a
request during a read sets "again" and one more read follows; only a change of query drops the in-flight result.
Measure first: the guess ("slow query") was wrong.

## 23. Maps need a key

Colours, pin sizes and dashed lines mean nothing to a field person without one. Every map gets an (i) that opens a
sheet drawing each symbol exactly as the map does (reuse the real pin widget), one plain sentence each; the map
widget adds the symbols it draws by itself (your dot, clusters) so no screen forgets them.

## 24. Dashboard lessons of the same day (web)

- **Never broadcast a record on a public channel.** A Reverb/Pusher key is public by design (it ships in the web
  bundle and the app), so `new Channel('users')` with the account in the payload let anyone collect staff names,
  emails and phones. Send ids on private channels and let the screen refetch with its own permissions.
- **Leaflet's first click and a scrolling panel**: Leaflet 1.9 focuses the map on the first mousedown and restores
  the *window's* scroll. In an app whose content panel scrolls, focus scrolled the panel between mousedown and
  mouseup (measured 12 to 306 px), so the first click on a marker was lost. Patch the keyboard handler to
  `focus({ preventScroll: true })`.
- **PrimeReact redraws a row only when its data changes**: state used inside a column body (a checkbox's ticked)
  must ride in the row data.
- **Load-test data must be whole**: applications without their approval trail made three bugs appear (no history,
  no "who decides next", approved = 0). A generator writes what the real engine writes.

## 25. The round of 30 Nov, evening

- **Never wait on GPS before showing what the person just did.** A KYC photo appeared seconds after the camera closed
  because the code awaited a location fix before saving. Save and show the photo first; put the place on it when the
  fix arrives (only on the same file, still waiting to upload).
- **Read and change are two actions.** A completed KYC opened as the form "disabled": ugly and confusing. A read-only
  page (sections, photos, checks, who and when) with an Update button only when a change is allowed now. Loan
  applications already had this (status page with Edit).
- **Sync now shows before it acts.** Me's Sync now opens the list of what waits (each record opens: its visit, its
  prospect, the client's KYC or Loan tab), and its Sync now says what happened: offline, Letshego not reachable, or
  what is left with each reason. One action, the same words everywhere.
- **The ring is checked on the phone every time.** With Wi-Fi but the server unreachable, a check-in left "for the
  server to judge" was never judged. The phone's distance check stands whenever the server does not answer.
- Positions on setup lists: [../laravel/sort-order-move-up-down.md](../laravel/sort-order-move-up-down.md). The splash:
  [android-animated-splash.md](android-animated-splash.md).

## 26. The phone test of 30 Nov night

- **A child row needs its owner, not just its parent.** Loan photos were keyed (client, kind), so the second loan of a
  customer showed the first loan's photos, and removing them sent another application's photo id ("not on this
  record"). Key every attachment by the record it belongs to; before the record has a server id, by its local ref,
  moved to the server id on the first send. SQLite cannot change a UNIQUE constraint: rebuild the table in the
  migration (create, copy, drop, rename).
- **Save the form's own row.** "Update whatever is in progress for this client" let a stale unsent row take a new
  application's place. A form carries its row's local id; a new one gets a fresh ref when the form opens.
- **Check what the server will refuse before sending it**: the product's amount and term limits are on the phone,
  so say the server's own sentence under the field.
- **A count the screen shows at start must be asked at start.** The bell's badge waited for a 30 s timer, so after
  signing in it looked empty.
- **Clear every per-person cache at sign-out**, including "last answers" caches (the next person saw the last
  person's Me figures).
- **A refresh must not bring a skeleton back**: show a placeholder only before the first read; a reload keeps what
  shows. Make shared loads single-flight.
- **Offline-first includes the small actions**: drop and reopen were online only. Queue them on the row with their
  own column, skip that row in server merges until sent, list them in Waiting to send, and let deleting there cancel
  the action, never the record.

## 27. The second phone test of 1 Dec

- **A placeholder that comes back on a reload moves everything under it.** The jump the user saw on the targets card
  came from the section above it: an empty state swapped for a taller skeleton tile whenever its list reloaded. Fix
  the class, not the card: every "is loading" placeholder is shown only before the first read (`readOnce` flags), and
  checked on the phone by sampling frames after a tab switch (12 screenshots over 6 s, the area's pixels hashed).
- **A cache a list filters must hold the whole list.** Targets were refreshed by replacing the cache with page one;
  filters and paging on the phone then silently missed older ones. Read every page, then replace once.
- **Periods filter by overlap**, not by start: "this month" holds what began last month and runs into it.
- **"Offline" only when the phone has no connection.** A server that did not answer is said as that, with Try again.
- **Help is not decoration**: how-to sentences go behind an (i) (one shared `InfoTip`), statuses stay on screen; chips
  say the stage's own name, with an (i) saying what each holds.
- **Gibberish must not reach a parse**: cap digits in amount fields (an `int.parse` of 20 digits throws), use
  `tryParse`, stop text at the API's column length, and hold money to what the products lend, on the phone too.
- **A launcher test command is not a launch.** `am start -n` without the LAUNCHER category opened a second task in
  Recent apps (`taskAffinity=""`); a real icon tap or a notification-shaped intent reused the one task. Start test
  launches with `monkey -p <pkg> -c android.intent.category.LAUNCHER 1`.

## 28. The officer's walkthrough of 1 Dec

- **An overlay above the navigator hides nothing from accessibility.** The app lock was a `Stack` over the
  `MaterialApp.builder` child: the screen showed the lock, a screen reader (and `uiautomator`) read the whole page
  beneath. Wrap the child in `ExcludeSemantics(excluding: locked)`. And a dialog from that overlay has no navigator (or
  opens beneath it): confirm in place.
- **Every lock needs a way out** that keeps unsent work: sign out the forced way (drafts kept for that person).
- **A clean-up after sign-in must not take the person who just signed in.** Clearing another person's drafts cleared
  the cached profile saved a moment before; the next start opened on sign-in. Re-save it, and restore a session with a
  token but no cache by reading the profile online.
- **"Latest record" rules need an order of importance**, not just newest: a paid-out loan outranks a newer unsent draft.
- **One field, one meaning**: a "location" edit that changes a place nothing uses (the capture point) while check-ins
  use another (the lead's) reads as a broken geofence. Offer the edit where it matters, and log every move.
- **Three money figures in a row of thirds get shrunk**; give each its own line, label left, full value right.

## 29. Testing offline with a USB cable in (1 Dec)

- **WiFi off is not offline when the phone reaches the API over USB** (`adb reverse tcp:8000 tcp:8000`). The server
  answers, so sign-in and the emailed code work, while Android's connectivity says "none". The app trusts Android
  for some loads and the server for others, and the result looks broken: Where you work empty, "No routes
  assigned", empty figures, yet sign-in passed. **To test offline: `adb reverse --remove-all` (or unplug) and WiFi
  off**. **Back online over USB needs the mapping again**: `adb reverse tcp:8000 tcp:8000` and `tcp:8080` (Reverb) after every reconnect or `--remove-all`; WiFi alone never reaches the laptop, since `localhost` in the build is the phone itself, so the app keeps saying "No internet connection" until the mapping is back.
- **Don't gate a read on the platform's network flag.** It can say offline while the server answers (a tether, a
  VPN, some phones) or online while nothing gets through (a captive portal). Try the request; really offline it fails
  at once and the phone's copy stays. Keep the flag for what the person sees (the Offline banner) and for retry timing.
- **Ask what a screen shows before calling it a bug**: here the fix was small (two reads), the rest was the setup.

## 30. History that survives a reopen (1 Dec)

- **A state that can be undone needs its own rows, not columns on the record.** Withdrawn columns on the
  application were cleared by Reopen, so History lost the withdrawal. One append-only row per withdrawal, marked
  reopened, keeps the story; the record's "current withdrawal" is the open row.
- **Read events from the rows that hold each occurrence** (each approval round is a submission), never from a
  "latest" column that the next occurrence overwrites.
- **A rebuild in development is the user's call when it wipes their test data**; save their accounts and places
  first (a JSON outside git), put them back after, and say what does not come back (an uploaded photo's link).

## 31. The officer offline (1 Dec)

- **A badge and its list must come from the same download.** The count was the server's figure; the notices came
  only when the list was opened; offline the phone held none, so the badge vanished and the list was empty. Fetch
  the first page with the count (it carries the count) and keep it.
- **A cached server view goes stale the moment the phone does work offline**: add the phone's waiting steps to it, and
  read the server again when a sync finishes, or the screen shows neither.
- **A form's "done" must not depend on the network**: completing closed the KYC only when it was sent; offline the
  person was left on "Save changes" wondering.

## 32. Release key, Google sign-in, a sharp logo (1 Dec, closing)

- **One release key for the whole team, from the first build anyone hands out.** (A NEW key is right here because
  nobody used the app yet; once people use an app daily, keep the key their phones have: see
  `android/app-signing-keep-the-key-people-have.md`, NICE 9 Dec.) Two laptops' debug keys meant
  testers uninstalled (losing unsent work) whenever they switched builds. Make the keystore once (`keytool
  -genkeypair ... -storetype PKCS12 -keyalg RSA -keysize 4096 -validity 10000`, passwords random, passed with
  `-storepass:env`), keep it and `key.properties` outside every repo with a README (what it is, never in git or chat,
  back it up: lose it and every phone must uninstall), point `android/key.properties` at it, and register its SHA-1 and
  SHA-256 in Firebase (Project settings > the Android app > Add fingerprint). Leave a colleague's debug fingerprint
  there for their local builds. Prove it on a phone: the new key over the old one is refused
  (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`), then the next build with the same key updates in place and keeps the session.
- **Google sign-in: read the failure's place.** "Activity finished with error" inside Google's own screen (logcat
  `Auth.Api.Credentials`) = the signing key's SHA-1 is not registered for the package. The picker and consent passing
  but the API answering "Google could not confirm this sign-in" = the app's `serverClientId` is not the client the API
  checks `aud` against. Test with an address that has no account: the API's "No Letshego account uses this Google
  address" proves the whole chain without needing a real account.
- **A grainy logo is the artwork, not the scaling.** Check first: the asset's pixels against the size drawn times the
  phone's density (240 dp x 2.6 = 630 px from a 900 px file is fine); then look at the file itself. Here both PNGs had
  been scaled up from a small compressed copy (smeared edges, noise). Draw simple marks as vectors (a `CustomPainter`
  with the brand's paths; the dashboard's SVG had them) and set names as text; ask the client for the official SVG for
  the full wordmark.
- **Do not ask for what the role cannot have.** A sales agent asked for loan products, purposes and the current visit on
  every refresh and got 403 each time: read the cached profile's permissions (the API's own `permission:` lists) and
  skip the call; when nothing is known yet, ask and let the server decide.
- **Bigger text on sign-in**: field labels 15, subtitle 16 on a phone held outdoors; a layout test that taps a button
  near the bottom of the 800 x 600 test screen must `ensureVisible` first, as a person scrolls.

## 33. Forms that close, forget and hide what is missing (15 Dec)

- **A silent save must never close a form.** The KYC saved itself between sections and closed whenever the saved
  record came back "completed". An already completed KYC always does, so "Next: ID & photos" shut the form on Update
  KYC. Close only on the save the person asked for (`complete || (!quiet && result.isCompleted)`).
- **`DropdownButtonFormField` reads `initialValue` only when it is first built.** Filling the form in after it was
  drawn left Gender, Marital status and Occupation blank while the text fields showed their values. Fill in
  everything before the first draw (keep the spinner up until then).
- **Dropdown menus are wider than their field by default** (16 px left, 24 px right of the text):
  `ThemeData(buttonTheme: ButtonThemeData(alignedDropdown: true))` once in the app theme puts every menu over its
  field.
- **Show what is missing on the field, not only in a message.** A list at the bottom and a snack bar were missed
  ("most people forget the checks"); a red border and the reason under each field (and tick) after the first
  Validate, plus opening the section of the first one, is what a web form with zod already does. Keep the rules the
  API enforces; the people asking to "remove the checks" were really asking to see what was pending.
- **A role the app does not serve is refused before anything downloads, and never stranded**: the API answers
  `role_not_on_app` at sign-in (the app says it is the app in a header); the app shows the reason and Sign out
  (architecture/offline-first-sync-at-scale.md, "The first sign-in on a new device").

## 34. Instant from the phone: indexes, one lock, memory, a skeleton only for a wait (15 Dec)

- **Index every column a row is looked up by, from the first table.** Letshego's phone database had one index in
  all; "this client's lead / visits / KYC / applications" each scanned the whole portfolio. Measured on a PC: 2 to
  4 ms a lookup at 20,000 leads and 40,000 visits, 0.003 ms indexed; a phone is several times slower, and a record
  makes six of them. Add the index in the same migration as the column (`CREATE INDEX IF NOT EXISTS`), and validate
  the indexes like columns.
- **sqflite runs every read and write one at a time behind one lock** (its docs: a global mutex). A long sync
  transaction makes the screen's reads wait behind it: milliseconds become seconds. Keep write transactions short
  (a page at a time), never `getAll()` to find one row, and remember the sync's own "does this row exist?" checks
  need the same indexes.
- **The screen reads the phone, never the network** (Flutter's offline-first guide: the repository is the source of
  truth; the network is a background job). Opening a record must not trigger a pull: a pull runs on its own schedule
  and a change notifier redraws what is open.
- **WhatsApp's way: what you saw last is there at once.** Keep the last-read rows of recent records in memory for the
  session and show them in the first frame, then refresh behind; pass the list row into the detail screen so its
  header is drawn before any read.
- **A skeleton is for a wait, not a blink.** Show it only if the read takes longer than about 300 ms; a fast read
  that flashes a skeleton (or makes a card "drop in") looks broken. Spinners only for pull-to-refresh and a button
  at work.
- **Measure on the phone before calling anything slow**: a `debugPrint('[record] read in N ms')` shows in a release
  build's `adb logcat -s flutter`.
- **Iterate with `flutter run` and hot reload**, not an APK per change: `flutter run -d <phone>
  --dart-define-from-file=env/test.json`, then `r` (hot reload, under a second) or `R` (hot restart). A release APK is
  only for handing out. A debug build is signed with the laptop's debug key, so it cannot replace the team-signed app
  without uninstalling it once (unsent work goes with it); a second app id (`.dev`) avoids that but must be added in
  Firebase too.

## 35. Lessons from NICE's field app on the S10 (24 Dec 2026)

The same rules, found broken in another team's Flutter app (NICE, sqflite + Provider):

- **Never delete what the phone holds before the server has answered.** Its Customers list deleted the territory's
  saved customers, then asked the server; opened offline, the list came back empty. The fix is section 34's rule as
  stale-while-revalidate: show the saved page at once (a skeleton only when there is none), ask the server behind
  it, upsert what comes back and show the server's page. Only the person's own refresh (pull down, the sync button)
  may drop the saved rows a list covers, and only after the fresh page has arrived; a search never drops anything
  (the server searches fields the phone cannot).
- **One signed-in person per phone: a sign-in replaces, never appends.** It saved each sign-in as a new users row
  and read the first at start-up. Once the server refused a token (401), every start loaded the old token and went
  back to sign-in, for ever. Clear the saved user (and their channel, regions) in the sign-in itself; when it is a
  different person, also drop the reference lists saved for the one before (agents, customers) with the paging
  marks that would stop them loading again. Unsent work is a separate question: never send one person's unsent work
  under another's sign-in, and never drop it silently (section 6).
- **A "time is after now" refusal in a local test: check the test server's clock before touching the rule.** The
  S10's check-in was refused by `before_or_equal:now`; the phone was right to the second and the PC serving the local
  API was 33 seconds slow. "Set time automatically" was ON, yet Windows' last successful sync was 16 days old
  (Settings, Time & language, Date & time, "Last successful time synchronization"): Windows syncs only about weekly,
  the syncs had been failing, and a PC drifts a few seconds a day. **Sync now** on that screen fixed it at once.
  Phones and real servers both take network time (the live API matched Google to the second), which is why no live
  project ever hit it, and why it shows only when the laptop is the server and the request arrives within the drift.
  A tolerance added for it was a false fix and was removed the same day. Check first, in PowerShell, with an outside
  source: `(iwr -Method Head https://www.google.com -UseBasicParsing).Headers.Date` against
  `(Get-Date).ToUniversalTime()`, and the same `Date` header of the API you test against.
- **Whatever picks the current record, everything that depends on it must follow.** Choosing the agent from a new
  list did not reload Home's target card, which only the old picker's callback refreshed. Listen to the provider and
  reload when the id changes, instead of wiring each place that can change it.
- **Driving a phone with adb**: `input text` goes to whatever has focus, and a field moves when the keyboard opens;
  hide the keyboard (`keyevent BACK`) and read the boxes' bounds from `uiautomator dump /dev/tty` before each tap.
  Flutter text fields ignore Ctrl+A: clear with `KEYCODE_MOVE_END` and enough `67` (DEL) presses. Point a debug
  build at the PC's API through the cable with `adb reverse tcp:8000 tcp:8000` and `http://127.0.0.1:8000`; remove
  the reverse to play "server unreachable" without losing adb. Press BACK only while the keyboard is up (`dumpsys
  input_method | grep mInputShown=true`), or it leaves the screen. Read a debug build's SQLite to check what is really
  saved: `adb exec-out run-as <package> cat app_flutter/<name>.db > phone.db`, then open it with Python's sqlite3.
- **A list with filters is a cache keyed by the filter, like TanStack Query: never blank it on a filter change.** NICE's
  lists (orders, stock counts, visits, expenses, days off) deleted their saved rows and showed a skeleton on every
  open and every period chip, online or not, and the table only ever held the last answer. The pattern that fixed all
  eight (one mixin, `SavedPeriod`): (1) the local read filters the saved rows by the same filter as the server (the
  business day of each row's date; a row with several days, like a day off, by any of them) and shows them at once,
  with a thin progress bar, a skeleton only when nothing is saved; (2) when page 1 arrives, delete only the saved rows
  of that scope and period the answer proves gone: not in the answer and, unless the answer is the whole period, not
  older than its oldest row (older ones belong to pages not fetched yet); upsert the answer, read again; (3) offline,
  delete nothing; (4) the fetch remembers the filter it started with and deletes nothing if the user changed it
  meanwhile. Watch for tables with no unique server id (visits, expenses here): an upsert there adds a duplicate, so
  delete the saved copy of each answered row first, and never the phone's own unsent rows. A parent saved again gets
  its children (items, dates, statuses) replaced, or the old ones stay ("1 item" showed 2).
- **Dark mode comes from the app's own setting when MaterialApp has no dark theme.** NICE keeps dark mode in a
  provider and builds one light ThemeData, so `Theme.of(context).brightness` is always light: every widget that asked
  Theme (a no-connection card, a filter card, the toasts) stayed white on dark screens, and with no `darkTheme` Flutter
  painted white behind every page as it opened or closed (white flashes on every Back). Give MaterialApp a `darkTheme`
  built from the app's own palette (its page, surface and border colours in the ColorScheme, `canvasColor`,
  `cardColor`, the dialog colour) and `themeMode` from the setting: Flutter's default dark greys made every unstyled
  card and dropdown look foreign ("faint black"). Keep the light theme as it was.
- **Shadows are neutral.** A brand-blue shadow at 40% is a halo on white and a glow on navy ("the shadows don't match
  the cards"): one helper (NICE's `AppShadow.tint`) gives a soft slate in light mode and a soft black in dark mode, and
  every card shadow goes through it.
- **Nothing slow before the saved rows show.** Secure storage takes a few hundred milliseconds on Android: a screen that
  cleared its paging marks there before reading SQLite showed a skeleton on every open. Show the saved rows first.
- **"No connection" is news, not an error, when the work is saved.** A check-in saved on the phone showed a red "Sync
  Error: Server is unreachable"; say "Saved on this phone, it goes when the connection is back". And say "could not
  reach the server" once in a while (two minutes), not on every screen and send: the list already shows its card.
- **Drive every screen and every action, not the ones you changed.** Driving Activity Log, More, Expenses, Days Off,
  Surveys, notifications and settings one by one found: an Edit button that did not exist (its code did, unreachable,
  and failed twice once reached), status chips that had never matched anything, an empty PDF field, a keyboard
  popping up after a picker, "01 hrs ago", a warning icon over "nothing is wrong", em dashes on screen.
- **Code stamped from a template needs its own check.** Four screens generated from one text template got paging keys
  with a doubled underscore (`__KEY__` replaced inside `___KEY___`), so they never cleared their paging marks and
  stopped asking the server; the analyzer cannot see a wrong string. After stamping, grep the result for the pattern
  you meant, and look at what the app actually requests (here: the provider's "asked the server" log line was missing).
- **A photo from the server is cached on the phone, or it is not there offline.** NICE's profile photo used
  `Image.network`: with the server off (the laptop's API stopped when VS Code closed) Home showed the initials after
  any navigation and the full-screen view a broken-image icon, and the owner read it as "the photo is not stable".
  `cached_network_image` for every server picture (avatar, full screen, anything shown again): the same URL is one cache
  entry, so a photo seen once shows offline and after a restart. Placeholder and error widget are the initials (small)
  or a plain sentence ("The photo cannot be shown now: the server could not be reached"), never Flutter's broken icon.
  Test it the way it fails: load once online, `adb reverse --remove`, force-stop, reopen, then open every place the
  photo appears.
- **"Could not reach the server" is not "the server failed".** My profile showed "Could not read your profile" when the
  connection was refused: `http.ClientException` (refused), `SocketException` (no network), `TimeoutException` and
  `HandshakeException` are all one case, no connection, and get the calm "No connection" card. Keep the red error for
  an answer the server actually sent (4xx/5xx). Classify once in the API controller, not per screen.
- **Viewing is a page, editing is a form: never the same screen, and never a form of disabled fields.** NICE's My
  profile opened straight into the edit form. The owner: "view should not be the same as edit", as the dashboard's
  Profile (name, role and status on top, labelled values in sections, an Edit Profile button). On the phone: My profile
  is labelled values in cards (details, where you work, which messages reach you), the photo full screen on a tap, and
  one Edit profile button that opens the form. A greyed-out form is not a view: it reads as "you cannot change this".
- **A form starts from the record the page already holds, and shows nothing it does not know.** The edit form set its
  SMS switch to On by default, fetched the profile again, and flipped it to Off seconds later: a lie on every open. Hand
  the loaded record to the form (`EditProfileScreen(initial: me)`), no second fetch; a value not known yet (opened
  offline) is null and shows a skeleton the shape of its control (a grey pill for a switch), never a default, and a
  save leaves an unknown value out so the server keeps it. Same rule as the web's "a create form never waits on a fetch
  for what its picker already loaded".
- **A Save that stops on a field must say so.** The empty phone field was scrolled off-screen above the password, so
  Save "did nothing". Any failed check shows "Check the fields in red." (and the field says what is wrong).
- **An account the app cannot work with is refused by the server, in words the person can act on.** A field user with
  no channel made the app's sign-in crash in red ("type 'Null' is not a subtype of type 'Map<String, dynamic>'"). The
  server's app sign-in now answers 403 "Your account is not complete: it has no channel. Ask your administrator to open
  your account in Users on the NICE dashboard, set the channel, then sign in again." (the same rules as the Users
  form), so every app version already on phones shows it; the app also reads a missing field as empty, never crashes.
  The account came from a seeder that ran before any channel existed: seeded demo accounts skip the form's rules, and
  they must not be attached to real regions (their password sits in the repo).
- **After touching sign-in, sign in fresh, with a test account built like a real one.** Every phone test reused the
  session from before the sign-in code changed, and both throwaway accounts lacked the channel every real rep has; the
  crash showed only on the dev server's first fresh sign-in. Give a test account the role's whole shape (channel,
  region, agents, customers), clear the app's data (`pm clear`), and sign in once on every build that touches sign-in.
- **A profile screen saves through the same route as the dashboard**, asks for the current password on every save
  (a wrong one is marked on its field, not a toast), sends a photo as multipart under the API's size limit (shrink with
  the picker's `maxWidth`/`imageQuality`), and updates the saved signed-in user after a save so Home's name and photo
  follow at once. Fixed lists (gender) are the API's enum values, never the app's own words.

## 36. Agent habits

- Writing multi-line Dart or Python through a Bash heredoc failed again and again on quotes; write the script with
  the file tool and run it.
- When the user asks for something "like MRDRS", open the MRDRS note first and copy what it settled, item by item.
- **Look before reseeding a local database.** `migrate:fresh --seed` for a browser test wiped five test accounts the
  user had made only locally (15 Dec); the setup file saved last time had gone with the old scratchpad. Before a
  reseed, list what is not from the seeders (users, branches) and save it somewhere that lasts.
- **Never edit code through a double-quoted PowerShell string** (25/12, NICE, twice in one day). PowerShell reads
  `${page}` and `$noun` inside "..." as its own (empty) variables: a Next.js link became `href={`?tab=uploads`}` and the
  dashboard opened `/dashboard?tab=uploads`; a Dart help text lost its noun ("checked in at that  that day"). Write the
  change with the file tool, a script file (Python, reading the file as bytes), or single-quoted PowerShell strings;
  then grep the diff for empty interpolations (`{`?`, double spaces) before committing. A `.Replace()` on a line that
  also appears with more indentation matches both copies: anchor on something unique.
- **Before a rule refuses on missing data, count the missing data** (25/12, NICE): the sell-in check-in radius needs the
  agent's saved location, and 2,048 of 2,056 active agents had none, so the rule as asked would have refused almost
  every first check-in. Run the count on production read-only, before building, and put the number to the owner.
- **A batch of many changes is committed one change at a time, even when files mix them** (25 Dec, NICE: 59 + 230 +
  104 files became 8 + 10 + 10 commits). Stage whole files where a file holds one change; where it holds two, stage
  chosen hunks with `git diff -- <file>` filtered to those hunks and `git apply --cached --recount` (a small script;
  `git add -p` is interactive). On Windows pass the patch as bytes: a text pipe turns LF into CRLF and the patch no
  longer applies. Lint the staged copy (`git show :<file> > tmp; php -l tmp`), not the working file. Unstage anything an
  earlier `git mv` left in the index before the first commit, or it rides along. Order commits so the shared helper
  comes before its users.
