# A fixed +3 in the app and the web; the business zone from the server; half-open day ends

> **For:** NICE (`D:\coding\new wave\nice phase two\nice-system-workspace`)
> **From:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`), written 16/12/2026
> **Status:** Resolved in NICE on 17/12/2026 (API, web and app `farouk`; see below)
>
> **What was found and done (17/12/2026):**
> 1. **Valid in shape, no wrong figure in Uganda** (Kampala has no daylight saving, every rep and admin is in Uganda;
>    the app's fixed `+3` was even safer than the phone's clock for a phone set to the wrong zone). Done anyway, the
>    way Letshego did: the API sends `business_timezone` (`config('app.business_timezone')`) in `/login`,
>    `/get-logged-in-user`, `/app-login` and `/check-auth-token` (`AuthController::businessClock()`, test
>    `BusinessTimezoneInAuthAnswersTest`, 6 tests). App: `lib/services/business_clock.dart` (the `timezone` package,
>    **`latest_all` data: `Africa/Kampala` is an alias the default `latest` data leaves out**, found by the tests: the
>    zone silently failed to set and the tests passed only because the PC is on Kampala time; now they assert the
>    zone in use), kept in preferences for offline starts, replaces `ApiDates.kampalaOffset` (journey plan's today,
>    Daily lists, `businessDay`/`dayOf`) and the 10 list screens' Today/This week/This month presets; tests
>    `test/business_clock_test.dart` (7). Web: `lib/businessDate.ts` takes the zone from `setBusinessTimezone()`
>    (AuthProvider, sign-in), real zone rules through `Intl`, the viewer's zone until known; test project `logic`
>    (`e2e/logic/business-date.spec.ts`: identical to the old `+03:00` for 5,000 instants, a London 23/25 hour day).
>    The 24 charts' `moment().endOf("day")` were left: they are date-picker DEFAULTS, the person's own pick (§1).
> 2. **Found on the way:** the app's start-up check `/check-auth-token` had **no route** on the API (404 on every
>    start, read by the app as "could not tell", so a revoked token was never noticed). Added in the `auth:sanctum`
>    group; tokens are revoked only at logout (that phone) or for an inactive account, so no active rep is affected.
> 3. **Day ends:** no `DATETIME(6)` (152 migrations), every write whole seconds. Not rewritten (about 110 bounds, no
>    figure would change); `tests/Unit/WholeSecondDateColumnsTest.php` fails the day a migration adds fractional
>    precision, with a self-check that it catches the shapes. API guide `docs/timezone-handling-guide.md` §11.

## The problem

The rule was sharpened on 16 Dec 2026 (`ai-agents/dates-and-timezones-with-an-ai-agent.md` §1): UTC to store and
send; **the business's zone for what the business counts, sent by the server and applied with real zone rules**;
the person's clock for what they read and pick; **never a fixed offset in code**. NICE's API follows it (UTC, the
MySQL session pinned, `BUSINESS_TIMEZONE`, bare days as Kampala days), and the app sends moments as UTC with `Z`.
What is left is the "Kampala is +3 all year" shortcut written into the app and the web, the same shortcut MRDRS
removed today:

1. **App:** `ApiDates.kampalaOffset = Duration(hours: 3)` decides the business day for the journey plan and the daily
   lists. Right for Uganda; wrong the day a market in another zone is added, and a second copy of `.env`'s setting.
2. **Web:** `lib/businessDate.ts` builds days with `BUSINESS_UTC_OFFSET = "+03:00"`: the same.
3. **Inclusive day ends** (`23:59:59.999` on the web, `endOfDay()` on the API, `moment().endOf("day")` in charts)
   instead of "before the next day's start". No NICE column keeps fractions of a second today (0 `dateTime(..., 6)`
   in the migrations), so nothing is lost now; the half-open form `[from, to)` is the standard and safe if a column
   ever gains precision.

## The proof (read-only, 16/12/2026)

- `nice-flutter-mobile-app/lib/services/date_time_sevice.dart:51` (`kampalaOffset`), used in
  `providers/sell_out/sell_out_journey_plan_provider.dart:56` and `screens/sell_out/my_daily_lists.dart:169`.
- `nice-next-js-phase-two/lib/businessDate.ts:11` (`BUSINESS_UTC_OFFSET = "+03:00"`), lines 26 and 67 (`23:59:59.999`).
- `nice-laravel-api-pase-two/app/Http/Controllers/Api/DashboardStats/HomeInsightsController.php:104, 172, 216, 252`
  (`endOfDay()` bounds); `app/Console/Commands/Reports/SendSellinFulfilmentReportCron.php:125, 136`.
- Fine: `ApiDates.moment()` (UTC with `Z`), `momentFromString()` (old naive SQLite rows made explicit), the API's
  UTC session pin and `BUSINESS_TIMEZONE`.

## The fix (when NICE is next touched; no hurry)

1. The API sends `config('app.business_timezone')` in its `/me` (or config) answer; the app keeps it with the session
   and uses the `timezone` package (`TZDateTime.now(location)`) instead of `kampalaOffset`; the web reads the same
   answer (Luxon `setZone`) instead of `"+03:00"`. Missing: the device's clock, never a fixed offset.
2. Day ranges as `>= start of the first day` and `< start of the day after the last`; build the next day by calendar
   arithmetic, never `+ 24 hours`.

## Tests that prove it

- The journey plan's "today" at a fixed instant (`2026-11-30T21:30Z`) is 1 December for a Kampala business, whatever
  the test machine's zone.
- With a test-only `DATETIME(6)` table on MySQL: a row at `23:59:59.999999` business time is inside its day; the next
  midnight is not.

## MRDRS files to copy from

- `uhfmris-flutter/lib/core/time/business_time.dart` and `test/core/business_day_wire_test.dart`.
- `mrdrsapi/app/Support/DateBounds.php`, `tests/Feature/DateBoundsMicrosecondsTest.php`.
- `mrdrsdash/lib/format.ts` (`dayStartInstant`, `dayAfterStartInstant`).
