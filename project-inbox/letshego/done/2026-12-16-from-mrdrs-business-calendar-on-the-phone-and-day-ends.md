# The business calendar on the phone, the zone in one place, and half-open day ends

> **For:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`)
> **From:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`), written 16/12/2026
> **Status:** Resolved in Letshego on 17/12/2026 (API f3ee8e3, web e938252, app ddada7a, workspace 3543869)
>
> **What was found and done (17/12/2026):**
> 1. **Valid, and wider than the note:** besides the dashboard's month, the app's week and three-day trend, Me's
>    month (unsent work added to the server's figures) and week label, and the sales agent Home's week start and
>    today's count were all on the phone's clock. Fixed: the API sends `business_timezone` in the sign-in answer,
>    `auth/profile` and `auth/check-app-status`; the app keeps it in its preferences (offline starts) and
>    `lib/utils/business_clock.dart` (the `timezone` package) works out today, week and month on it, the phone's clock
>    only when it is unknown. Tests: `test/utils/business_clock_test.dart` (30 Nov 21:30 UTC is December in Kampala,
>    a late Sunday in UTC is Monday's week, London's summer day starts, an unknown zone falls back to the phone),
>    `auth_provider_test` (the zone used and kept at sign-in).
> 2. **Valid:** the web's `BUSINESS_TIMEZONE` constant is gone; `lib/format.ts` `setBusinessTimezone` is called
>    inside AuthContext's profile fetch (before any page renders with the profile); the browser's zone stands in
>    until then. API `AuthTest` holds the field in all three answers.
> 3. **Valid in shape, no rows lost here:** no `DATETIME(6)` column, and every write keeps whole seconds (the `Moment`
>    cast and Eloquent format `Y-m-d H:i:s`), so `<= 23:59:59` equals `< next 00:00`. Rewriting about 50 report
>    queries to half-open would change nothing and risk the reports, so instead `TimezonesTest` holds the rule on
>    MySQL: no fractional-precision date column in `information_schema`, and a moment written at 23:59:59.6 stays in
>    its day (MySQL would round it into the next). The API's `timezone-handling.md` "Day bounds" says to go half-open
>    the day a column needs fractions.
> 4. Not done: the optional notice when the phone's clock differs from the business zone (the app now asks for the
>    right days either way).

## The problem

MRDRS found three time zone faults on 16 Dec 2026 after a second opinion, and Letshego has the same shapes. The rule
they break is in `ai-agents/dates-and-timezones-with-an-ai-agent.md` §1: UTC to store and send; **the business's
(branch's) zone for what the business counts**: today, this month, statistics and reports; **the person's own clock**
for what they read and pick.

1. **The app's dashboard decides "this month" and "today" on the phone's clock.** It then sends bare dates, which the
   API reads as Kampala days. An agent's phone set to the wrong zone (a phone bought abroad, or set to UTC) asks for
   the wrong period near midnight and on the 1st. The API reads the days right; the phone picks the wrong ones.
2. **The business zone is written in the browser code** as well as in `.env`: two copies of one setting. The day a
   second country or a branch in another zone comes, they disagree.
3. **A day ends at 23:59:59.999999 (inclusive), not at the next day's start (exclusive).** Laravel binds a Carbon
   as `Y-m-d H:i:s`, so the bound reaches MySQL as `23:59:59`. A row kept with fractions of a second in a
   `DATETIME(6)` column at 23:59:59.4 falls outside the day. MRDRS's version (a "+1 ms" end) missed `23:59:59.999500`.

## The proof (read-only, 16/12/2026)

- `letshego-flutter/lib/providers/dashboard_provider.dart:100-105`: `final now = DateTime.now(); final from =
  DateTime(now.year, now.month);`, sent as bare `from` / `to` days.
- `letshego-nextjs/lib/format.ts:37`: `export const BUSINESS_TIMEZONE = "Africa/Kampala";`.
- `letshego-laravel/app/Support/BusinessDate.php:46`: `endOfDayUtc()` = `->endOfDay()->utc()` (inclusive end).
- Fine as they are: `letshego-flutter/lib/data/list_query.dart` (a list's Today / This week filters are the person's
  own pick: their clock is right there), and the API's `BusinessDate` reads every day on one configured zone.

## Checks to run first

1. `grep -rn "DateTime.now()" letshego-flutter/lib | grep -i "dashboard\|report\|target\|period"`: every place the app
   decides a business period itself.
2. `grep -rnE "DATETIME\(6\)|dateTime\('[a-z_]+', 6\)" letshego-laravel/database/migrations`: if no filtered column
   keeps fractions, point 3 cannot lose rows today (still worth the half-open form).
3. Does any branch or agent work outside Uganda, or will it? If not, one business zone from the server is enough now.

## The fix

1. **The server sends its business zone** (in the sign-in or `/me` answer, from `config('app.business_timezone')`;
   per branch if branches will ever span zones). The app keeps it with the session for offline use, and works out
   "this month" / "today" on THAT zone with the `timezone` package (`TZDateTime.now(location)`). Missing (an older
   server): the phone's clock stands in. Never a fixed +3.
2. **The web reads the zone from the same answer**, not from a constant in `lib/format.ts`.
3. **Half-open ranges:** query `>= start of the first day` and `< start of the day after the last day`; drop
   `endOfDay()` as a bound. `[from, to)` needs no precision guess and is right on a 23 or 25 hour day.
4. Optional, cheap: a small non-blocking notice when the phone's clock does not keep the business's time (compare
   offsets over the coming year, not zone names: Windows calls East Africa `Africa/Nairobi`).

## Tests that prove it

- The dashboard's month on a fixed instant (`2026-11-30T21:30Z` is already December in Kampala) gives December
  whatever zone the test machine is in.
- A row at `23:59:59.999500` in a `DATETIME(6)` column is inside its day; one at the next day's `00:00:00` is not
  (on MySQL, not SQLite).
- A missing or unknown zone falls back to the device clock, never to a fixed offset.

## MRDRS files to copy from

- `uhfmris-flutter/lib/core/time/business_time.dart` (the facility calendar, `useZone`, `deviceClockDiffers`) and
  `test/core/business_day_wire_test.dart` (Kampala, Nairobi, London DST, a PC on UTC, month and year edges).
- `uhfmris-flutter/lib/core/auth/device_session.dart` (`facilityTimezone` kept offline, set at sign-in and by `/me`).
- `mrdrsapi/app/Support/DateBounds.php` and `tests/Feature/DateBoundsMicrosecondsTest.php` (half-open, on MySQL).
- `mrdrsdash/lib/format.ts` (`dayAfterStartInstant`).
