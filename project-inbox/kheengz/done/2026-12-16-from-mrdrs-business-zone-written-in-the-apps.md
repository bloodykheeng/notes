# The business zone is written in the apps; a fixed +3 fallback; half-open day ends

> **For:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`)
> **From:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`), written 16/12/2026
> **Status:** Resolved in Kheengz on 17/12/2026 (API 46775af, web 757965b, app 2ecff88, all on `farouk`; workspace
> D55 and the lesson written the same day)
>
> **What was found and done (17/12/2026):**
> 1. **Valid.** The website's `lib/format.ts` and the phone's `lib/period.ts` each had `"Africa/Kampala"` written in.
>    Check 1: D40's places already plan for shops in Kenya and beyond, and Kigali is UTC+2, so a zone in the apps would
>    be wrong one day. Fixed the Letshego way: the API sends `business_timezone` in `auth/login`,
>    `auth/email/verify`, `auth/profile` and `auth/check-app-status`. The website sets it in AuthContext's profile
>    fetch before the dashboard renders (`setBusinessTimezone`, luxon `IANAZone.isValidZone`). The phone keeps it in
>    secure storage, restores it before the splash goes, and works out Home's today, week, month and year on it.
>    Test: `AuthTest` ("tells the web and the phone app the business zone").
> 2. **Valid.** The phone's fixed `+ 3 * 3_600_000` fallback is gone: a missing or unknown zone uses the phone's own
>    date. Checked with a throwaway Node script run under PC zones UTC, London, Kampala and Los Angeles: 30 Nov 21:30
>    UTC is December for Kampala and November for London, London's summer day is right, Kigali stays on 30 Nov, and
>    the fallback follows the PC's own day. The phone app has no unit-test runner; adding one is a dependency change,
>    left for the owner.
> 3. **Valid in shape, no rows lost here.** Check 2 found no migration with a fractional column, and every write
>    keeps whole seconds. The website's period picker also sends an inclusive last moment (`endOf("day")`), so going
>    half-open would change the API, the web and the phone together for no row gained. Held instead by
>    `tests/Feature/BusinessDayBoundsTest.php`, the same choice Letshego and NICE made:
>    - a migration declaring fractional precision fails, on SQLite and MySQL (the pattern checks itself);
>    - a fractional column in `information_schema` fails on MySQL;
>    - a moment written at 23:59:59.6 stays in its day;
>    - a bare day is read on the configured zone (London, Kampala).
>
>    API `docs/timezone-handling.md` "Day bounds" says to go half-open everywhere the day a column needs fractions.
> 4. **Per-shop zone not built:** no vendor runs outside UTC+3 yet. D55 says it moves onto the vendor or shop then, as
>    a server-only change, since the apps take whatever zone they are sent.
>
> Checks: Pest 235/235 on SQLite (1 MySQL-only skip) and 235/235 on MySQL; PHPStan clean; Pint passed; tsc and eslint
> clean on the web and the phone.

## The problem

MRDRS settled on 16 Dec 2026 (after a second opinion) that **the business's own zone decides its today, months and
reports, and that zone belongs to the business on the server**, sent to the apps (per facility there: Kampala,
Nairobi). Kheengz gets the calendar right (the owner's figures are Kampala days wherever the phone is), but:

1. **The zone is a constant in the phone app and in the web app**, a copy of `BUSINESS_TIMEZONE` from `.env`. As a
   marketplace, a vendor in Nairobi or Kigali would need its own days; today that means a new app build.
2. **A phone without time zone data falls back to a fixed UTC+3** ("Kampala is UTC+3 all year"). The owner's rule is
   no fixed offsets; and a fixed fallback is silently wrong for any vendor outside East Africa.
3. **A day ends at 23:59:59.999999 (inclusive)**, not at the next day's start. Laravel binds a Carbon as
   `Y-m-d H:i:s`, so the bound reaches MySQL as `23:59:59`; a row kept with fractions of a second at 23:59:59.4 falls
   outside the day.

## The proof (read-only, 16/12/2026)

- `kheengz-mobile/src/lib/period.ts:8`: `export const BUSINESS_TIMEZONE = "Africa/Kampala";` and lines 31-33: the
  `+ 3 * 3_600_000` fallback.
- `kheengz-nextjs/lib/format.ts:13`: the same constant.
- `kheengz-laravel/app/Support/BusinessDate.php:46`: `endOfDayUtc()` = `->endOfDay()->utc()`.
- Right already: the API pins the MySQL session (`DB_TIMEZONE=+00:00`), stores UTC, and reads bare days as business
  days (`ReportScope`).

## Checks to run first

1. Will a vendor or shop ever be outside Uganda? If yes, the zone goes on the shop (or vendor) row now; if not, one
   server setting sent to the apps is enough.
2. `grep -rnE "DATETIME\(6\)|dateTime\('[a-z_]+', 6\)" kheengz-laravel/database/migrations`: which filtered columns
   keep fractions (point 3 loses rows only there).

## The fix

1. The API sends the business zone (or the shop's) in its `/me` or config answer; the phone keeps it for offline use,
   the web reads it from the same answer. Remove both constants.
2. No fixed fallback: without zone data, use the phone's own clock and show nothing worse than that.
3. Half-open ranges: `>= start of the first day` and `< start of the day after the last`; drop `endOfDay()` bounds.

## Tests that prove it

- `periodRange('month')` at a fixed instant (`2026-11-30T21:30Z`) gives December for a Kampala shop and November
  for a London shop, whatever the test machine's zone.
- A row at `23:59:59.999500` (DATETIME(6), on MySQL) is inside its day; the next day's `00:00:00` is not.

## MRDRS files to copy from

- `mrdrsapi/database/migrations/2026_06_24_000001_create_facilities_table.php` (`timezone`, IANA, validated with
  `timezone:all`), `app/Http/Controllers/DeviceController.php` (sent with the facility), `tests/Feature/FacilityTimezoneTest.php`.
- `mrdrsapi/app/Support/DateBounds.php`, `tests/Feature/DateBoundsMicrosecondsTest.php`.
- `uhfmris-flutter/lib/core/time/business_time.dart` (the same idea for a Dart app).
