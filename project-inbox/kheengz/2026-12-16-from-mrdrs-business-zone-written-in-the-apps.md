# The business zone is written in the apps; a fixed +3 fallback; half-open day ends

> **For:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`)
> **From:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`), written 16/12/2026
> **Status:** Open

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
