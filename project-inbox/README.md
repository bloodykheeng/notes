# Project inbox: lessons one project leaves for another

One place for notes that one project's work found for another project ("Alpha has the same MySQL timezone bug",
"Letshego should copy NICE's foreign-key rule"). Before 18/11/2026 these sat in `notes-for-<project>/` folders inside
the project that wrote them, so nobody working in the other project saw them. The last of those folders were moved
here on 03/12/2026 (from Alpha, NICE, GiftNest and Kheengz).

**Notes are never deleted.** A finished note moves into `done/` and stays there, so a later agent can read what was
found, what was fixed and why, and not make the same mistake again.

## Layout

```
project-inbox/
  README.md                       this file: rules, the open list, who has done what
  <receiving project>/            alpha, sds, letshego, nice, elevate-pesa, giftnest, mrdrs, kheengz...
    YYYY-MM-DD-from-<source project>-<topic>.md      open: still to check and apply
    done/
      YYYY-MM-DD-from-<source project>-<topic>.md    resolved (or found not to apply), kept for reference
```

Every note starts with a header block:

```
> **For:** <receiving project> (its folder on this laptop)
> **From:** <source project> (its folder), written DD/MM/YYYY
> **Status:** Open | Resolved in <project> on DD/MM/YYYY (commits) | Did not apply (why)
```

## When you are in the source project (writing a note)

1. Check the other project's code read-only first, so the note says what is true there, not what you assume. Change
   nothing in the other project.
2. Write it in `project-inbox/<receiving project>/`, with the header, the problem in one paragraph, the proof (file and
   line), the checks to run, the fix, the test that proves it, and the source project's files to copy from.
3. Add it to **Open now** and add one row per receiving project to **Who has done it** below.
4. Commit and push coding-notes. Never a `notes-for-<project>/` folder in a project.

## When you are in the receiving project (the user says "check coding-notes for lessons")

1. Read the open notes at the top of `project-inbox/<this project>/` (not `done/`). For each one: run its read-only
   checks first; apply only what holds, with tests.
2. Mark it **Resolved** at its top (date, commits, tests, what did not apply).
3. **Tick this project's row in "Who has done it"** (the date and the commits). The row stays as the record.
4. Move the note into `project-inbox/<this project>/done/` (keep the file name; `git mv`), take its line out of
   **Open now** and add it to **Done**. Never delete a note.
5. Commit and push coding-notes (and the project's own repos for the fix).

## Open now

| For | Note | From |
| --- | --- | --- |
| SDS | [2026-11-12 Google sign-in, codes reused after a delete, loading and crash screens](sds/2026-11-12-from-alpha-google-sign-in-numbers-loading-crashes.md) (**critical:** anyone can sign in as any user; still open 03/12/2026) | Alpha |
| SDS | [2026-11-14 MySQL session pinned to UTC](sds/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) | Elevate Pesa |
| SDS | [2026-11-29 Time zones and the Next.js upgrade](sds/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego |
| GiftNest | [2026-11-12 Money numbers in the wrong month and reused, loading and crash screens](giftnest/2026-11-12-from-alpha-numbers-loading-crashes.md) | Alpha |
| GiftNest | [2026-11-15 Found while copying the foundation (numbers "highest + 1" and more)](giftnest/2026-11-15-from-kheengz-found-while-copying-the-foundation.md) | Kheengz |
| GiftNest | [2026-11-16 Letshego shares the joingiftnest.com server; the MySQL session](giftnest/2026-11-16-from-letshego-shared-server-and-mysql-session.md) | Letshego |
| GiftNest | [2026-11-29 Time zones and the Next.js upgrade](giftnest/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego |
| Elevate Pesa | [2026-11-29 Time zones and the Next.js upgrade](elevate-pesa/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego |
| GiftNest | [2026-12-14 Inline rate limits share one counter](giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md) (the full write-up; the routes Kheengz copied) | Kheengz |
| Alpha | [2026-12-14 Inline rate limits share one counter](alpha/2026-12-14-from-kheengz-rate-limits-share-one-counter.md) | Kheengz |
| SDS | [2026-12-14 Inline rate limits share one counter](sds/2026-12-14-from-kheengz-rate-limits-share-one-counter.md) | Kheengz |
| NICE | [2026-12-22 Stop paying for SMS nobody reads](nice/2026-12-22-from-smsportal-stop-paying-for-sms-nobody-reads.md) | SMS Portal |
| NICE | [2026-12-22 The SMS gateway answers 200 to errors](nice/2026-12-22-from-smsportal-sms-gateway-answers-200-to-errors.md) | SMS Portal |
| GiftNest | [2026-12-23 A lost OlyCash callback is never recovered](giftnest/2026-12-23-from-smsportal-olycash-sales-list-never-finds-a-payment.md) | SMS Portal |
| GiftNest | [2026-12-22 The SMS gateway answers 200 to errors](giftnest/2026-12-22-from-smsportal-sms-gateway-answers-200-to-errors.md) | SMS Portal |
| Letshego | [2026-12-22 The SMS gateway answers 200 to errors](letshego/2026-12-22-from-smsportal-sms-gateway-answers-200-to-errors.md) | SMS Portal |
| Alpha | [2026-12-22 The SMS gateway answers 200 to errors](alpha/2026-12-22-from-smsportal-sms-gateway-answers-200-to-errors.md) | SMS Portal |
| Letshego | [2026-12-25 With Reverb down, a stored save answers 500](letshego/2026-12-25-from-smsportal-reverb-down-breaks-a-save.md) | SMS Portal |
| GiftNest | [2026-12-25 With Reverb down, a stored save answers 500](giftnest/2026-12-25-from-smsportal-reverb-down-breaks-a-save.md) | SMS Portal |

## Done (kept for reference)

| For | Note | From | Resolved |
| --- | --- | --- | --- |
| Alpha | [2026-11-05 Reference numbers: UTC month, a deleted newest number reused](alpha/done/2026-11-05-from-nice-reference-numbers.md) | NICE | 12/11/2026 |
| Alpha | [2026-11-14 MySQL session pinned to UTC](alpha/done/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) | Elevate Pesa | 03/12/2026 |
| Alpha | [2026-11-29 Time zones and the Next.js upgrade](alpha/done/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego | 03/12/2026 |
| Kheengz | [2026-12-16 The business zone written in the apps, a fixed +3 fallback, half-open day ends](kheengz/done/2026-12-16-from-mrdrs-business-zone-written-in-the-apps.md) | MRDRS | 17/12/2026 |
| Letshego | [2026-11-12 Numbers reused after a delete, crash screens, sign-out in every tab](letshego/done/2026-11-12-from-alpha-numbers-loading-crashes.md) | Alpha | 16/11/2026 |
| Letshego | [2026-11-14 MySQL session pinned to UTC](letshego/done/2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md) | Elevate Pesa | 16/11/2026 |
| Letshego | [2026-12-14 A wrong role downloads everything, then is stuck with no way out](letshego/done/2026-12-14-from-kheengz-wrong-role-dead-end-after-download.md) | Kheengz | 15/12/2026 |
| Letshego | [2026-12-16 The business calendar on the phone, the zone in one place, half-open day ends](letshego/done/2026-12-16-from-mrdrs-business-calendar-on-the-phone-and-day-ends.md) | MRDRS | 17/12/2026 |
| MRDRS | [2026-11-29 Time zones and the Next.js upgrade](mrdrs/done/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego | 16/12/2026 |
| MRDRS | [2026-12-14 Inline rate limits share one counter](mrdrs/done/2026-12-14-from-kheengz-rate-limits-share-one-counter.md) | Kheengz | 16/12/2026 |
| MRDRS | [2026-12-14 An account the app does not serve (did not apply)](mrdrs/done/2026-12-14-from-kheengz-wrong-role-dead-end-after-download.md) | Kheengz | 16/12/2026 |
| NICE | [2026-11-29 Time zones and the Next.js upgrade](nice/done/2026-11-29-from-letshego-time-zones-and-nextjs-upgrade.md) | Letshego | 17/12/2026 |
| NICE | [2026-12-16 A fixed +3 in the app and the web; the zone from the server; half-open day ends](nice/done/2026-12-16-from-mrdrs-fixed-plus-3-in-the-app-and-web.md) | MRDRS | 17/12/2026 |

## Who has done it

One row per note and project. The project's agent fills in its row when it has read the note and applied it (or
recorded why not); a row is never deleted.

| Note | Project | Done (date) | Commit / what changed | What did not apply |
| --- | --- | --- | --- | --- |
| 2026-11-05 Reference numbers (from NICE) | Alpha | 12/11/2026 | API 781ce1f (`SerialCounter::take()`, `serial_counters`) | the date check (Alpha's casts differ) |
| 2026-11-05 Reference numbers (from NICE) | Letshego | 16/11/2026 | API c95e8cc | the UTC month (already Kampala's) |
| 2026-11-12 Lessons from Alpha (numbers, screens, Google) | Alpha | 12/11/2026 (the source) | API 781ce1f, 47780a0, 35e996c; web 6def517, eb047bf, 86dcda2 | |
| 2026-11-12 Lessons from Alpha (numbers, screens, Google) | SDS | | | |
| 2026-11-12 Lessons from Alpha (numbers, screens, Google) | GiftNest | | | |
| 2026-11-12 Lessons from Alpha (numbers, screens, Google) | Letshego | 16/11/2026 | API c95e8cc, 6f6c018; web 7c7e205, 5d9b502 | the two-series-same-stem test (Letshego has one numbered series) |
| 2026-11-14 MySQL session pinned to UTC | Alpha | 03/12/2026 | API e74772f (pin + test; laptop rows moved +3h) | servers already on UTC: nothing moved |
| 2026-11-14 MySQL session pinned to UTC | SDS | | | |
| 2026-11-14 MySQL session pinned to UTC | Letshego | 16/11/2026 | API 7331b54 (`config/database.php`) | |
| 2026-11-15 Found while copying the foundation (from Kheengz) | GiftNest | | | |
| 2026-11-16 Shared server and MySQL session (from Letshego) | GiftNest | | | |
| 2026-11-29 Time zones and the Next.js upgrade | MRDRS | 16/12/2026 | app 58bc3ac (BusinessTime), mrdrsdash 6d5f0dd (format.ts), mrdrsapi 941e2cf (DateBounds) | Next.js already on 16.4.6 |
| 2026-11-29 Time zones and the Next.js upgrade | NICE | 17/12/2026 | with the MRDRS note: API 9679782, web 84a7b25, app fd38438 | the Next.js upgrade (already 16.4.6); NICE pickers snap to the BUSINESS day by its own decision |
| 2026-11-29 Time zones and the Next.js upgrade | Alpha | 03/12/2026 | API 0c74639, web 892fa1e (Next 16.4.6), 671b823 | business-day data (NAV, breaches, statements, fund reports) kept on business days; firebase 13 and xlsx wait for the owner |
| 2026-11-29 Time zones and the Next.js upgrade | SDS | | | |
| 2026-11-29 Time zones and the Next.js upgrade | GiftNest | | | |
| 2026-11-29 Time zones and the Next.js upgrade | Elevate Pesa | | | |
| 2026-11-29 Time zones and the Next.js upgrade | Letshego | 29/11/2026 (the source) | API 9d64eb9, web 9100c07 | the audit of plan/target periods, date of birth, disbursement day and the app is tracker row 55 |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | Kheengz | 11/12/2026 (the source) | API 4851f2f (`throttle:N,1,<name>`, tests/Feature/RateLimitsTest.php) | |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | GiftNest | | | |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | Alpha | | | |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | SDS | | | |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | MRDRS | 16/12/2026 | mrdrsapi 6a8c01d: 17 limits named, `RateLimitsTest` | |
| 2026-12-14 Wrong role: download first, dead end after (from Kheengz) | Letshego | 15/12/2026 | API fad49e2 (`FieldAppAccess`, `AuthTest`), app bc5c264 (`NotForThisAppScreen`) | a separate "Sign in as someone else" button (Sign out lands on sign-in) |
| 2026-12-14 Wrong role: download first, dead end after (from Kheengz) | MRDRS | 16/12/2026 | nothing to change | did not apply: no role refusal in MRDRS; what was seen was an old pre-encryption copy opened from Windows search |
| 2026-12-14 Inline rate limits share one counter (from Kheengz) | NICE, Letshego, Elevate Pesa | 14/12/2026 (checked by Kheengz, read-only) | | did not apply: NICE and Letshego have one unnamed limit each (nothing to share with), Elevate Pesa has no rate limits at all |
| 2026-12-16 Business calendar on the phone, zone in one place, half-open day ends (from MRDRS) | Letshego | 17/12/2026 | API f3ee8e3 (`business_timezone`, `TimezonesTest` whole seconds), web e938252 (`setBusinessTimezone`), app ddada7a (`BusinessClock`) | half-open bounds (no fractional columns: held by a test instead); the clock-differs notice |
| 2026-12-16 Business zone written in the apps, fixed +3 fallback, half-open day ends (from MRDRS) | Kheengz | 17/12/2026 | API 46775af (`business_timezone` in login, email verify, profile, app status; `AuthTest`; `BusinessDayBoundsTest`), web 757965b (`setBusinessTimezone` in AuthContext), app 2ecff88 (zone kept in secure storage, no fixed +3); workspace D55 | the half-open rewrite (no fractional column; a test holds it on SQLite and MySQL); the per-shop zone (no vendor outside UTC+3 yet, D55) |
| 2026-12-16 Fixed +3 in the app and web, zone from the server, half-open day ends (from MRDRS) | NICE | 17/12/2026 | API 9679782 (business_timezone in 4 answers, the missing check-auth-token route, WholeSecondDateColumnsTest), web 84a7b25, app fd38438 (1.13.17+3), live dev + production 17/12 | the half-open rewrite (no fractional column; a test holds it instead) |
| 2026-12-22 Stop paying for SMS nobody reads (from SMS Portal) | NICE | | | |
| 2026-12-22 The SMS gateway answers 200 to errors (from SMS Portal) | NICE | | | |
| 2026-12-22 The SMS gateway answers 200 to errors (from SMS Portal) | GiftNest | | | |
| 2026-12-22 The SMS gateway answers 200 to errors (from SMS Portal) | Letshego | | | |
| 2026-12-22 The SMS gateway answers 200 to errors (from SMS Portal) | Alpha | | | |
| 2026-12-25 With Reverb down, a stored save answers 500 (from SMS Portal) | Letshego | | | |
| 2026-12-25 With Reverb down, a stored save answers 500 (from SMS Portal) | GiftNest | | | |
| 2026-12-25 With Reverb down, a stored save answers 500 (from SMS Portal) | SDS, MRDRS | 25/12/2026 (checked by SMS Portal, read-only) | | did not apply: SDS wraps an event that does not wait for the commit, MRDRS sends after the answer |
