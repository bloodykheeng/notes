# Offline-first data flow in Flutter: pages that open complete (Drift, one owner, watched queries)

Learned on the Letshego field app, 15-16 Dec 2026 (Flutter, Android, a Laravel sync API). The full record with the
numbers is in that app's repo: `docs/farouk/2026-12-16-data-flow.md`.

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
2. **Moving a big sqflite app at once:** declare the tables in `.drift` files with the exact current columns (dump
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

## Tests that prove it

- Each person's file is separate; the file on disk is encrypted.
- The old file moves in once, unsent rows of every kind included, then is deleted; another person's old file is left;
  a copy that finished without the delete is not doubled.
- The record's watch: shows a write to this client; ignores a write to another client; two pages both update.
