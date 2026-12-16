# Offline-first data flow in Flutter: pages that open complete (Drift, one owner, watched queries)

Learned on the Letshego field app, 15-16 Dec 2026 (Flutter, Android, a Laravel sync API). The full record with the
numbers is in that app's repo: `docs/farouk/2026-12-16-data-flow.md`.

## Checklist before you say a screen is "instant" (read this first, every time)

Every line below is a mistake an agent made on Letshego and the user found on the phone. Check each one.

1. **Nothing on screen waits for the network.** Not a list, not a record, not a tab, not a History, not approval
   rounds, not photos seen before. What the server computes is kept on the phone and drawn at once; the server is
   asked quietly and the page redraws only on a difference. A spinner or skeleton in front of a server call is the
   bug. (Letshego, 16 Dec: the History tab, a skeleton on every tab switch; the loan History, a 2 s spinner.)
2. **Tabs are rebuilt when you switch.** A tab that reads in `initState` reads again on every switch: hand it its
   data from the record's own read (or keep it alive), never let it fetch.
3. **A page opens with its data.** The opener reads (milliseconds on Drift) and pushes the page with it; the page
   then watches its tables. No read in `initState` that leaves a first frame empty.
4. **A skeleton only for a real wait**: show it after 200 ms, never at once. A grey flash before rows that took
   10 ms to read is still a flash.
5. **One owner per fact.** Never two sources (a provider's copy and the database) for the same thing on one page:
   it flickers between them.
6. **Optimistic changes carry an unsent mark** on their row, or the next refresh puts the server's old copy back
   (offline reads of notifications came back unread).
7. **The keyboard is part of "instant".** A search field keeps focus when you open a result; the keyboard slides
   over the new page and comes back on Back. Every search field: `onTapOutside` lets go.
8. **Prove it on the phone with frames**, not a log line alone: `adb shell screenrecord`, frames tiled with ffmpeg
   (section "Prove instant with frames" below). Before and after, both recorded.
9. **Integration tests against the live app never use `pumpAndSettle`.** It waits until nothing moves, and a live
   app is never still (a sync's spinner, a skeleton during a download): Flutter documents it, and the test sits for
   ever on a screen that looks right. Wait for an explicit condition per step (`waitUntil(... reason: 'the Add
   prospect form')`, so a failure says what never came), and pump a few frames for transitions. To find what keeps
   drawing: `SchedulerBinding.instance.transientCallbackCount` and the spinners on screen with their ancestors
   (Flutter's own `debugAssertNoTransientCallbacks` reports an error and fails the test, so do not call it there).
11. **A spinner that never stops is a bug.** Letshego's lists showed a spinner at their foot whenever there were
    more rows than shown, not only while the next page was read: it said "loading" when nothing loaded and kept the
    phone drawing frames (battery). Found by counting running animations on an idle Home (two, then zero after the
    fix). A spinner is shown only while the work it stands for runs.
13. **A stand-in built on the phone is not the phone's copy of the server's.** Letshego built a client's History from
    the phone's records for offline; online it drew that first and replaced it with the server's in a snap (other
    wording, extra steps): it looked like another person's History. Say which a copy is (`fromServer`), fetch the
    server's early (as the record opens), and online wait briefly (up to 3 s, a skeleton after 200 ms) rather than
    draw the stand-in; offline it shows, said so. The same for any section kept only after a first online read.
12. **A phone test runs with nobody at the phone.** A test cannot tap Android's permission dialog: grant the runtime
    permissions from the host (`adb shell pm grant <package> android.permission.ACCESS_FINE_LOCATION`, and the
    others), again every few seconds for the whole run, because `flutter test` reinstalls the build (Letshego:
    `tool/run_integration_test.sh`). `flutter test` on a device removes its build when it ends: the app "closing by
    itself" is that.
10. **Release builds print too**: `debugPrint` timings (`[record] read in 5 ms`, `[list] ... read in 12 ms`) show
    in `adb logcat -s flutter` on the build the testers use, so measure there.

## The symptom

- "When I open a client, it is empty first, then things appear. The second time it is instant."
- "Offline, things show at once but the values shake or change."
- "It should be like WhatsApp: you open a chat and things are already there."

## What was actually wrong (look for all of these)

| Smell | Why it shows | What to do |
| --- | --- | --- |
| A page reads its data in `initState` | Its first frames draw with nothing; the data lands a few frames later | The opener reads (or already holds) the data and passes it in; the page's first frame is complete |
| The same fact from two places (the page's own read and a shared provider's `current`) | The provider fills in pieces (the row, then its photos, then a notice): the page redraws between them, "shaking" | One owner per kind of data; the page draws only from it |
| A header that guesses a default ("Lead") until the read lands | The value visibly changes | Show nothing (keep the space) until the real value is in hand |
| One global "something changed" counter | Every listening page re-reads everything on any download | Change notices per table, and drop a re-read that found nothing new for this record |
| Pages that call the network when they open (read, fetch, write, read, notify twice), plus a 30-second timer | Extra writes compete with reads; double redraws | The network belongs to sync (periodic pull, push, live hints, reconnect, pull-to-refresh); pages read the phone only |
| **sqflite: one connection, every query through the platform bridge** | A read waits in the queue behind other queries and writes: measured 13-50 ms of queue for a 14-29 ms read, and writes of up to 246 ms at start-up | Drift on a background isolate with WAL and a read pool |

## Measure before fixing

Log three times separately (`adb logcat -s flutter`):

1. How long the page sat empty after opening.
2. How long a `select 1` waited (the queue): it costs nothing to run, so its time is all queue.
3. How long the real read took, and what was writing at the time (wrap every batch write in a timer that names it).

"Instant the second time" usually means the first read waited behind something. Measure the queue before adding
a cache; a static `Map` cache inside a screen hides the problem and adds stale data and eviction rules.

## The fix that held

1. **Drift, not sqflite**, for the records: watched queries across tables, background isolate, read pool,
   typed migrations, encryption (SQLite3MultipleCiphers via `package:sqlite3`, the key pragma first on every
   connection). Drift does not encrypt by itself: check the file on disk does not start with `SQLite format 3`.
2. **Moving a big sqflite app at once** (then **remove sqflite entirely**: Letshego read the old file for the one-time
   move with `package:sqlite3`, which Drift already ships, copying only the tables and columns both files have, so even
   an older schema moves): declare the tables in `.drift` files with the exact current columns (dump
   `sqlite_master` from a fresh database), so the models' `toDbMap`/`fromDbMap` stay. Keep the controllers' SQL and
   run it through Drift's `customSelect` / `customInsert` / `customUpdate` with `readsFrom` / `updates` naming the
   tables: that is what makes watched queries re-run. A thin adapter with sqflite's call shapes (query, insert,
   update, delete, batch, transaction) turns ~260 call sites into a few changed imports.
3. **One encrypted file per person** (shared phones): keep who is signed in next to the token in secure storage,
   so start-up opens the right file before reading the saved profile. A forced sign-out keeps the file and its key
   with only the unsent rows; drafts can never be sent under another account because another person has another file.
4. **The one-time move from the old plain file:** open it with the old code (so older schemas reach the last
   version), check its owner, copy every row of every table in one transaction with a marker row, compare row
   counts, and only then delete the old file. Interrupted: nothing kept, try again next start. Never wipe on failure.
5. **A repository per aggregate** (a client's record = six tables): `load(id)` reads them together; `watch(id,
   after:)` listens to Drift's `tableUpdates` for those tables, re-reads, and emits only if this record's rows
   changed (compare the rows, so a write to another client is dropped).
6. **The opener reads, then pushes the page with the record.** No timeout that would open a half-filled page as
   complete; a skeleton only for a real wait (over 300 ms).
7. Remove a page's own network call only after checking that sync covers it. Here that check found a real gap: the
   sync download carried each KYC's photos but the app dropped them; the page had been hiding it by fetching.

## sqflite or Drift: the downsides of each (so the choice is made knowingly)

| | sqflite | Drift |
| --- | --- | --- |
| Where queries run | One connection on the platform side; every query crosses the platform bridge and waits its turn (measured: 13-50 ms of queue for a 14-29 ms read) | A background isolate (the screen's thread stays free) with WAL and a read pool: reads do not queue behind writes |
| Reacting to changes | Nothing built in: you write your own change events or a global "something changed" counter, and screens re-read everything | Watched queries re-run when a table they read is written; `tableUpdates` for an aggregate of several queries |
| Encryption | Not with the plain plugin: the file is readable (the SQLCipher plugin is end of life) | SQLite3MultipleCiphers through `package:sqlite3`, the key pragma first on every connection; check the file on disk |
| Schema and migrations | Hand-written `ALTER TABLE` steps (Letshego reached 23); easy to get a column order or a forgotten step wrong | Declared tables (Dart or `.drift` SQL), a schema version, migration helpers and testable schema snapshots |
| Tests | Needs `sqflite_common_ffi` and workarounds (its 10 s lock watchdog left fake timers pending in widget tests) | `NativeDatabase.memory()`; real files in tests work the same as on the phone |
| **Downsides of Drift** | | **Code generation** (`build_runner`): slow and memory-hungry on a big schema in one file (MRDRS: 6 GB, never finished): use modular generation, one file per area. **Two kinds of Dart** to read (tables + generated code). **The isolate** adds a hop per query (fine for reads of rows, not for thousands of tiny calls: batch them). **Native SQLite** is compiled by a build hook (the build machine needs internet once). Watched queries **re-run on any write to the table**: an aggregate should compare its rows before redrawing. A bigger APK (about +1 MB for the native library). |
| **Downsides of sqflite** | Simple to start, no code generation, small; fine for a tiny cache with no reactivity and no secrets | |

**Rule for new Flutter apps here:** Drift from day one when the app works offline, holds anything personal, or has more
than a few tables. sqflite only for a throwaway cache. Moving later costs a migration of every user's data (done
once, carefully, section "The fix that held" item 4) — cheaper never to need it.

## Signing out with unsent work (what we settled)

- **The person taps Sign out:** refused while anything is unsent; the dialog says how many and offers **Send now**
  (with "Sending…"; signs out if everything went) and **See and delete** (the list, each with its reason if refused,
  delete one made by mistake). Never "sign out anyway" (an unsent record is someone's visit). Offline: no Send now,
  "they go when you are back online". Industry practice agrees: sync first, warn before anything unsent is lost
  ([Hoodie](https://www.github.com/hoodiehq/hoodie-account-client/issues/137),
  [Google Open Health Stack offline guidelines](https://developers.google.com/open-health-stack/design/offline-sync-guideline),
  [web.dev sign-out](https://web.dev/articles/sign-out-best-practices)).
- **Forced sign-out** (the server refuses the session: a new password set elsewhere, a password reset, an admin's
  new password, Forgot PIN on the lock screen; sessions never expire on their own): rare. Nothing unsent: the
  person's file and key go. Something unsent: only those rows stay in **their own encrypted file with its key**, and
  the sign-in screen tells whoever is there: "3 records by Joel Mugisha are kept on this phone, not sent yet. They
  are sent when Joel signs in again." Another person signs in to their own file and can neither see nor send them;
  **no one else's sign-out removes them or their key** (wipe secure storage, then put back other people's kept work).
- **Deactivated account:** the phone is wiped, unsent work included (that person may no longer use it).

## New-device sign-in alert (built for Letshego, 16 Dec 2026)

A lending app should tell people when their account signs in from a device it has not seen (as banks and Google do).
Each install keeps a random device id (secure storage; the web keeps one in the browser) and sends it with a readable
name at sign-in; the API keeps each person's devices; a sign-in from an unknown one queues an email (device, time in
the business zone, "if this wasn't you, change your password: it signs out every other device"). The first device of
a person is remembered silently (no flood of emails at roll-out). With a code emailed at every password sign-in, the
alert matters most for Google sign-in (no code) and as an after-the-fact warning. Built: a `user_devices` table
(one row per person and device id, first and last seen), the email from the sign-in itself (queued), and a "Devices
signed in" list on the web profile. The phone's id lives in the app's preferences (not secure storage, so it
survives a sign-out but not a reinstall: a reinstall is a new device, which is honest).

## Server-owned lists the phone changes offline (notifications, 16 Dec 2026)

Some lists are not downloaded records but the server's own pages (an inbox with server search). The phone still
keeps what it was shown, so it works offline. The trap: the person marks a notice read, or archives it, offline;
the phone changes its copy; the next online refresh **replaces the row with the server's copy, which is still unread
and not archived**, so the badge comes back and the archived notice returns to the inbox. A "best effort, the next
refresh reconciles" comment hid it: the refresh reconciled the wrong way.

The fix is the outbox idea at its smallest: the row carries what is unsent (`unsent_read`, `unsent_archive`); a
refresh keeps the phone's state for those rows; before each refresh the unsent changes are sent, and each mark is
cleared only when the server has it. A 4xx (gone, not theirs) clears the mark, a 5xx keeps it, no network stops and
waits; it never throws, so one bad notice cannot hold the inbox back. Test it as the person lives it: change offline,
come online with the calls failing (state must hold), then with them working (sent first, then the server's copy).

**Rule:** any optimistic local change to a row a refresh can overwrite needs an unsent mark, or the refresh undoes
it. Search the code for "optimistic" and "best effort" and check each one.

## Tests that prove it

- Each person's file is separate; the file on disk is encrypted.
- The old file moves in once, unsent rows of every kind included, then is deleted; another person's old file is left;
  a copy that finished without the delete is not doubled.
- The record's watch: shows a write to this client; ignores a write to another client; two pages both update.

## Server-computed sections: the phone's copy first (16 Dec 2026)

A History tab, an application's approval rounds, a photo: the server computes or holds them and the download does
not carry them. They still open from the phone. Keep the last answer on the phone, hand it to the page with the
rest of the record (Letshego's record read includes the kept History), draw it at once, ask the server quietly and
swap only on a difference. Before this, the History tab showed a skeleton on every tab switch (the tab is rebuilt
each time and asked the server each time) and the application's History spun about 2 s. A spinner or skeleton in
front of a server call is the old wiring; a skeleton is for a real wait only (show it after 200 ms, never at once).
Photos stay out of the download (data cost) but a photo seen once is kept in memory for the session (never on disk:
ID photos), cleared when the person's database closes.

## Prove "instant" with frames, not only logs (16 Dec 2026)

A log said the record opened in 7 ms, yet the person said the details came late. The frames showed why: the
search field kept its focus, so the keyboard slid away over the new page, and Back gave the focus back and the
keyboard came up again. Record the phone (`adb shell screenrecord --time-limit 6 /sdcard/x.mp4`, wait the full
time before `adb pull`, or the file has no index) and tile the frames (`ffmpeg -i x.mp4 -vf "fps=8,scale=180:-1,
tile=8x5" -frames:v 1 x.png`). Fix for the keyboard: every search field lets go on a touch elsewhere
(`onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus()`); Android does not do it by itself.

## A WebSocket channel signed for the old socket (16 Dec 2026)

Pusher-protocol servers (Reverb) sign a private channel for one socket id. On resume the socket reconnected while
the app was fetching a signature for the old id, sent it on the new socket and got 4009 "Connection is
unauthorized"; live updates stayed off until the next drop (a minute). After the signature returns, check the
socket and its id are still the ones it was asked for; on a 4xxx refusal close and reconnect, at most three in a row
(a server that keeps refusing must not be asked every two seconds).

## Pushed lists and counts: pre-read too, never draw 0 for "not read yet" (16 Dec 2026)

After the records opened complete, the lists did not: a list pushed from another page (a target's "See them", a
targets list, "My loan applications", a map with "66 leads" chips) drew its first frame empty with **0** in its
header, then the rows and the real counts a few milliseconds later. The person reads that as "0, then data", a bug.
Two rules:

- **The opener pre-reads a list as it does a record**: `Screen.open(context, query)` reads the first page and the
  header's counts from the phone (together, `(a, b).wait`; milliseconds) and pushes the page with them; the paged
  list takes that page (`initial:`) and draws it in its first frame with no read of its own.
- **A count not read yet is unknown, not 0**: keep it nullable and draw nothing until it is read. A tab built at
  start-up has the same first frame.

## A stage shown on a form comes from what the phone knows (16 Dec 2026)

"Edit lead details" said the person was a Prospect: the chip was hard-coded from when the form only made leads, and
the cached row says Prospect until the server is read again after a lead made offline. One function decides the
stage the phone knows (`stageOf(client, hasLead:)`: a lead on the phone is at least a Lead, a later stage is never
pulled back) and one widget draws it, and every form, header and menu that branches on the stage uses them. Search
for hard-coded stage words (`'Prospect'`) in widgets when a stage looks wrong in one place: it is rarely only there.
