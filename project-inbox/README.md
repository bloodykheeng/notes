# Project inbox: lessons one project leaves for another

One place for notes that one project's work found for another project ("Alpha has the same MySQL timezone bug",
"Letshego should copy NICE's foreign-key rule"). Before 18/11/2026 these sat in `notes-for-<project>/` folders inside
the project that wrote them, so nobody working in the other project saw them.

## Layout

```
project-inbox/
  <receiving project>/            alpha, sds, letshego, nice, elevate-pesa, giftnest...
    YYYY-MM-DD-from-<source project>-<topic>.md
```

Every note starts with a header block:

```
> **For:** <receiving project> (its folder on this laptop)
> **From:** <source project> (its folder), written DD/MM/YYYY
> **Status:** Open | Resolved in <project> on DD/MM/YYYY
```

## When you are in the source project (writing a note)

1. Check the other project's code read-only first, so the note says what is true there, not what you assume.
2. Write it in `project-inbox/<receiving project>/`, with the header, the problem in one paragraph, the proof, the
   checks to run, the fix, and the source project's files to copy from.
3. Commit it to coding-notes.

## When you are in the receiving project (the user says "check coding-notes for lessons")

1. Read `project-inbox/<this project>/`. For each open note: run its read-only checks first; apply only what holds.
2. Mark it **Resolved** (date, commit, tests, what did not apply) at its top.
3. **Tick this project's row in "Who has done it" below** (the date and the commit), so anyone can see which projects
   have read and applied a note and which have not. The row stays as the record.
4. Move the note into this project for history and reference (for example `docs/lessons-from-other-projects/`,
   keeping the file name), and delete it from the inbox. Commit both repos.

## Open now

| For | Note | From |
| --- | --- | --- |
| Alpha | [2026-11-14 MySQL session pinned to UTC](alpha/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) | Elevate Pesa |
| SDS | [2026-11-14 MySQL session pinned to UTC](sds/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) | Elevate Pesa |
| Letshego | [2026-11-14 MySQL session pinned to UTC](letshego/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) (already resolved there: move it into Letshego) | Elevate Pesa |
| MRDRS, NICE, Alpha, SDS, GiftNest, Elevate Pesa | 2026-11-29 Time zones done the owner's way, and the Next.js security upgrade (one note in each project's folder: `<project>/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md`) | Letshego |

## Who has done it

One row per note and project. The project's agent fills in its row when it has read the note and applied it (or
recorded why not); a row is never deleted.

| Note | Project | Done (date) | Commit / what changed | What did not apply |
| --- | --- | --- | --- | --- |
| 2026-11-14 MySQL session pinned to UTC | Alpha | | | |
| 2026-11-14 MySQL session pinned to UTC | SDS | | | |
| 2026-11-14 MySQL session pinned to UTC | Letshego | yes (pinned before the note) | `config/database.php` | |
| 2026-11-29 Time zones and the Next.js upgrade | MRDRS | | | |
| 2026-11-29 Time zones and the Next.js upgrade | NICE | | | |
| 2026-11-29 Time zones and the Next.js upgrade | Alpha | | | |
| 2026-11-29 Time zones and the Next.js upgrade | SDS | | | |
| 2026-11-29 Time zones and the Next.js upgrade | GiftNest | | | |
| 2026-11-29 Time zones and the Next.js upgrade | Elevate Pesa | | | |
| 2026-11-29 Time zones and the Next.js upgrade | Letshego | 29/11/2026 (the source) | API 9d64eb9, web 9100c07 | the audit of plan/target periods, date of birth, disbursement day and the app is tracker row 55 |
