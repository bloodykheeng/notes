# Dates and timezones: the rules, the traps, and how to check a whole app

**For:** an AI agent (or a developer) working on a Laravel API + Next.js web + mobile app where money and
activity are reported by day. **Worked example:** NICE (Kampala, UTC+3), fixed 05/11/2026. Read this before
touching any date, filter, report or chart.

---

## 1. The rules (one flow, no exceptions)

1. **Store UTC. Query UTC.** Laravel `app.timezone = UTC`; every datetime column holds a UTC instant.
2. **"A day" the business counts is the business's own day**: the zone of the facility, branch or shop (an IANA
   name such as `Africa/Kampala` or `Africa/Nairobi`, never `+03:00`), kept on the server. One config key
   (`BUSINESS_TIMEZONE`) while every site is in one zone; **a `timezone` column per site** as soon as sites can be in
   different countries (MRDRS, 16 Dec 2026: a Kenyan facility counts Nairobi days). Never the server's zone, never
   the viewer's. It decides where the business's today, a month, a report period and its statistics start and end.
3. **The viewer's timezone is for what a person reads and picks**: times shown, date pickers, a list's From / To.
   The browser and the phone convert UTC to local by themselves.

   **In a nutshell (three clocks, three jobs; settled 16/12/2026 after a second opinion):**
   - **UTC** = storing and exchanging time (database, API, sync, the wire).
   - **The business's (facility's) zone** = when its day, month and reporting periods start and end.
   - **The viewer's zone** = how people see and pick dates and times.

   **Which zone, when** (the owner's rule, 29 Nov 2026, checked against Stripe's and Square's reporting docs):

   | What | Zone |
   | --- | --- |
   | Everything a person sees or picks in the browser or the app: times shown, **date pickers**, a date of birth, export titles and file names | **the person's local time**. The picker works in local time; **the frontend converts the choice to UTC and sends UTC**; results come back in UTC and the UI shows them in local time (Luxon, `toLocal()`; Moment did the same) |
   | **Dates a frontend sends** (a report's Pick days, a list's From and To) | **UTC**, converted by the frontend (the first moment of the first day and the last moment of the last day, as picked). **The API uses them directly** as the query's bounds: no zone conversion on the server |
   | Dashboard figures and charts computed on the API **when no dates were sent** ("Today", "This month", month to date, NICE's sell-in cards) | **the business zone** from `.env` (`BUSINESS_TIMEZONE=Africa/Kampala`): the API works out the period's start and end in that zone, **converts them to UTC**, and queries with the UTC values. The owner's exact figures, whatever zone the server is hosted in |
   | Grouping a chart by day, week or month on the API | **the business zone** |
   | What the server runs on its own: crons, scheduled sends, the nightly auto-close | **the business zone** (`->timezone(config('app.business_timezone'))` on the schedule) |
   | Storage, the wire, the database session | **UTC** (`app.timezone=UTC`, `DB_TIMEZONE=+00:00`). **East Africa Time (or any local time) is never sent to the database**. The session pin is the API's only: the apps and the web have no database session, they convert to and from UTC |
   | **A mobile or desktop app that counts for the business itself, offline** (its dashboard's today and months, a report period such as DHIS2's week, month, quarter, the month in a record number) | **the business's (facility's) zone, sent by the server** at sign-in and on each `/me`, **kept with the session for offline use**, and applied with real zone rules (Dart `timezone` package, `TZDateTime`; Luxon `setZone`). A phone or PC set to the wrong zone, or a visitor's laptop abroad, then counts the same days as the facility. Missing (an older server): the device's own clock stands in. **Never a fixed offset, and never the zone written as a constant in the app** |
   | A day with no time (a date of birth, a report month) | a **calendar date**: never converted through the device's or the viewer's zone. On the wire either a bare `Y-m-d`, or (the house rule, no `date` columns) the first moment of that day in the **business's** zone, read back in the same zone, so the day is the same on any device |
   | A device whose zone differs from the facility's | a **notice that never blocks** ("times on screen follow this device; the facility's days follow the facility"). Compare the offsets over the coming year, not the zone names (Windows reports East Africa as `Africa/Nairobi`, the facility says `Africa/Kampala`: the same clock). Never change the device's settings |

   - In short: picker in local time → frontend converts to UTC → API and database in UTC → results back in UTC → UI
     shows local time. If no dates came, the API works out the period in the business zone, converts it to UTC,
     then queries.
   - A web app never forces a zone, never sends a zone name for this, and does no business-day maths of its own.
   - **An app that works offline is the exception**: it must count the business's days itself, so it gets the
     business's zone FROM THE SERVER (see the table) and keeps it. It still shows times on the person's clock.
   - **Posting data:** an instant goes out as UTC with its `Z` (`t.toUtc().toIso8601String()`); an offline record
     keeps the moment it happened (the server adds its own "received" time beside it, never instead of it); a
     calendar date goes out as a date. **Never convert a date-only value as though it were a moment.**
   - **Example:** a Kenyan facility (Africa/Nairobi) seen by an officer in Kampala and one in London: each sees the
     visit times on their own clock; both see the same "today", the same statistics and the same DHIS2 periods,
     counted on Nairobi days.
   - Sources: [Square, reporting time handling](https://developer.squareup.com/docs/reporting-api/cubes/time) (UTC
     for global totals, the location's zone for business days), [Stripe, time zone in reports](https://support.stripe.com/questions/time-zone-customization-changes-to-reports),
     [Microsoft, dates and times in reporting](https://learn.microsoft.com/en-us/xandr/invest/dates-and-times-in-reporting),
     [HubSpot thread](https://community.hubspot.com/t/select-time-zone-for-exported-reports/148282) (exports forced
     into the company zone gave global teams wrong meeting times).
4. **Clients send unambiguous values:** an instant with `Z` or an offset (`2026-11-04T10:00:00.000Z`), or a
   bare date for a whole day (`2026-11-04`). Never a naive `2026-11-04 13:00:00`.
5. **A bare date means the whole business day; anything with a time is used exactly.** A picked 1 pm to 3 pm stays
   1 pm to 3 pm. **Ranges are half-open, `[from, to)`:** the end of "to 5 Nov" is the START of 6 Nov, compared with
   `<`, never `23:59:59`, `endOfDay()` or "+1 ms" with `<=`. Laravel binds a Carbon as `Y-m-d H:i:s`, so an inclusive
   `23:59:59.999` reaches MySQL as `23:59:59` and a row kept with fractions (`DATETIME(6)`, 23:59:59.4) falls out of
   its own day (MRDRS, 16 Dec 2026). A client sending a picked day sends the next day's first moment as `to`. Build
   the next day by calendar arithmetic (`startOf('day').plus({days: 1})`), never `+ 24 hours`: a day with a daylight
   saving change is 23 or 25 hours.
6. **One helper turns request dates into query bounds** (`App\Support\DateBounds`). No controller hand-rolls
   date math.
7. **Moments are `dateTime`, in UTC. Calendar dates: a plain `date` in NEW projects (17/12/2026, see the end of this
   rule); the projects below keep their wrapped `dateTime` rule.** The original rule (Letshego's, adopted by NICE
   05/11/2026 at the user's request) reads: no `date` columns, every date is `dateTime` in UTC. A day ("from 9 November") is stored as **the first moment of that business
   day in UTC** (`2026-11-08 21:00:00` for Kampala, never UTC midnight), written through a `Moment` cast (a bare
   `Y-m-d` becomes that first moment; an instant is kept exactly), read back as the business day
   (`DateBounds::businessDayOf()` or a model helper such as `effectiveFromDay()`), never `->toDateString()`,
   which is the UTC day (the 8th). Compare a day with its first moment (`DateBounds::startInstant('2026-11-09')`).
   One column type, one way to write, one way to read. Prove it with a test that reads the RAW stored value.
   Calendar-date columns that already exist (an ERP's posting date) stay as they are.

   **Calendar dates (a date of birth) under this rule: wrap and unwrap with ONE zone** (settled 17/12/2026, after
   the owner asked "isn't a birthday just like a name?"). A birthday is a day, not a moment: it must read the same
   day for everyone, everywhere, forever.
   - The chain: **day picked → the first moment of that day in the business's (facility's) zone → UTC → stored →
     UTC → the same zone → keep only the day → shown as that day.** "1 Jan 1996" for a Kampala facility is stored
     `1995-12-31 21:00:00` and always comes back as 1 Jan 1996.
   - **Never the viewer's or the device's zone, at either end.** Wrapping on the device's clock or unwrapping on the
     viewer's clock moves birthdays by a day (a viewer in the USA, UTC-5, would see 31 Dec 16:00, so 31 Dec).
   - **Every reader unwraps.** The API sends a calendar date to a browser as plain `Y-m-d` text (unwrapped on the
     server in the record's zone); the browser shows the text and never converts it. An app unwraps with the zone it
     keeps for the facility. A screen that prints the stored value (`1995-12-31 21:00:00`) is a bug (MRDRS console,
     17 Dec 2026).
   - **The one trap: changing a site's zone.** If a facility moves to a zone with a DIFFERENT clock, every day already
     wrapped in the old zone unwraps a day off in the new one. Re-wrap its calendar dates in the same change: unwrap
     with the old zone, wrap with the new, mark the rows changed so devices pull them. Best done by the save that
     changes the zone, not left to a person (MRDRS: `App\Support\CalendarDays::rewrap`, called by the facility
     update, with a test). Same clock (Kampala to Nairobi): nothing is written.
   - Prove it with tests that run whatever zone the test machine is in: round trips in UTC+3, UTC+0 with summer
     time, and a device on the wrong zone.

   **NEW projects (from 17/12/2026): a calendar date is a plain `date` column.** The owner's decision after the
   wrapping above proved to carry a trap most agents would not know about. Moments stay `dateTime` in UTC; a value
   that is a day by nature (a date of birth, a report month, a day off, a plan date, a period's first and last day)
   is a `date`:
   - stored `1996-01-01`, sent and received as `1996-01-01` (bare `Y-m-d`, no time, no `Z`), shown as that day;
   - never converted through any zone, so nothing to wrap or unwrap, no zone-change trap, and the same day for every
     person, device and server;
   - "today" for comparing with it (is the plan for today? who has a birthday?) is worked out in the business's zone
     and compared as a `Y-m-d`;
   - in the app: keep it as a day (`DateTime(y, m, d)` locally, or a `Y-m-d` string), send `Y-m-d`, never
     `toUtc()` it; in the web: never `new Date('1996-01-01')` (that is UTC midnight, the day before in the
     Americas): keep it a string or use Luxon `DateTime.fromISO(day, {zone})` only to format it.
   **EXISTING projects already on the wrapped `dateTime` rule** (MRDRS, NICE, Letshego) keep it until they choose to
   move (a planned, backed-up migration, never a side job): follow the wrapping chain and the zone-change handling
   above exactly. Never mix the two for the same kind of field in one project.

## 2. Check the column kind before you change anything

| Kind | Example | Compare with | Group by day with |
| --- | --- | --- | --- |
| UTC instant (datetime/timestamp) | `order_date`, `checkin_date`, `created_at` | UTC instants | the business day: `DATE(CONVERT_TZ(col,'+00:00','+03:00'))` |
| Calendar date (a day, no time) | an ERP posting date `DATE` column (a real `date` type only) | the business calendar date (`Y-m-d`) | `DATE(col)` (already a business day) |

**Measure, do not assume:** compare a client-sent column with `created_at` on the same rows, and look at
the time-of-day distribution of a "date" column. Durations and before/after between two real instants are
timezone-free: leave them alone.

## 3. The traps (each one was live in production)

1. **Laravel does not convert a Carbon's timezone when binding.** `Connection::prepareBindings()` sends
   `$carbon->format('Y-m-d H:i:s')`. `Carbon::now('Africa/Kampala')->startOfMonth()` reaches MySQL as
   `2026-11-01 00:00:00` and is compared with UTC: 3 hours late. Wrap it: `->copy()->utc()`.
2. **An end date parsed as an instant is the start of that day.** `Carbon::parse('2026-11-05')` = 00:00 on
   the 5th: the whole last day is dropped. Every "month to date" link ends on today, so today vanishes and
   lists look empty early in the month.
3. **`DATE(col)`, `whereDate`, `whereYear`, `whereMonth` give the UTC day/month/year.** 01:30 in Kampala on
   1 March is February in UTC. Use business-day SQL, or query macros (`whereBusinessDate` etc.).
4. **The same in PHP:** `Carbon::parse($row->order_date)->startOfDay()` / `->format('Y-m-d')` = the UTC day.
   `->setTimezone(business tz)` first.
5. **`new Date("2026-11-01")` in the browser is UTC midnight** (03:00 in Kampala): build
   `${day}T00:00:00+03:00` (and `T23:59:59.999` for an end).
6. **Date pickers that snap on every change throw the chosen time away.** Snap only when the date changes.
6a. **A date filter written into the address must keep its time, on the business clock** (NICE, 23/12/2026). The first
   version of "filters in the URL" wrote `start_date=2026-08-02&end_date=2026-08-03`: the user's "02/08 1:00 PM to
   03/08 11:59 PM" came back after a reload as "02/08 12:00 AM to 03/08 12:00 AM", and the whole last day was gone
   (Total Visits: 0). The rule, both ways, in one helper:
   - **Write:** a start at its day's first moment, or an end at its day's last, is the bare day (`2026-08-03`, the
     whole day, as every link already writes it); any other time is written exactly, 24-hour, on the BUSINESS clock,
     seconds only when not zero (`2026-08-02T13:00`, `2026-08-03T23:30:15`). Never AM/PM, never `toISOString()` (an
     address in UTC confuses the reader), never the browser's own zone.
   - **Read:** a bare day is the start (or, for an end key, the end) of that business day; a time is that wall-clock
     time in the business zone, never `new Date("2026-08-02T13:00")` (that is the browser's zone).
   - Which edge: the key says it (`end_date`, `endDate` are ends). An end exactly at midnight is a real choice and
     stays `T00:00`, not "the whole day".
   - Prove it with a round-trip unit test (pick, write, read, same instant) for midnight, a minute, seconds, an end of
     day and an end at midnight, and a browser test that reloads and checks the request the API receives.
   NICE: `lib/businessDate.ts` `businessDateToUrl` / `businessDayFromUrl` / `businessDayEndFromUrl`, used by
   `lib/urlState.ts`; tests `e2e/logic/url-state.spec.ts`. Check every other project that puts dates in links the same way.
7. **MySQL `TIMESTAMP` columns are converted with the session timezone**, on write and on read (`DATETIME` never is),
   and the session zone defaults to the SERVER's. `app.timezone` / `APP_TIMEZONE` is PHP's clock only: Laravel sets the
   session zone only when the connection has a `timezone` key (`MySqlConnector`). Written and read on one server a
   `TIMESTAMP` round-trips whatever the zone; it goes wrong when the database **moves** to a server in another zone:
   mysqldump keeps the stored UTC values (`--tz-utc`, on by default), and the new server reads them in ITS zone.
   **The standard (the user's decision, 14/11/2026): pin every Laravel + MySQL connection to UTC**,
   `'timezone' => env('DB_TIMEZONE', '+00:00')` on mysql and mariadb, so the server's zone never matters. Real case:
   Elevate Pesa moved from Hostinger (UTC) to a Contabo VPS that runs **`Europe/Berlin`** (Contabo's default); the live
   app read every moved row 1 hour late (winter rows) or 2 hours late (summer rows), while rows written on Contabo read
   right, a mixed database. Berlin's summer time also makes MySQL reject some UTC writes in its spring-forward hour.
   **Adding the pin to an existing project shifts the rows written under the old session zone**, so first check the
   server (`timedatectl`; `select @@global.time_zone, @@system_time_zone`) and the data (a `DATETIME` written with
   `created_at`, read under both zones), then move the rows written under a non-UTC zone in the same deploy. A server
   already on UTC needs nothing. Laravel declined to make it the default ([laravel/laravel#6673](https://github.com/laravel/laravel/pull/6673),
   closed unmerged in 2025), so each project sets it.
8. **Not every business-time value is a bug.** Calendar-date columns must be compared with the business
   date. Converting them to UTC is the bug.
9. **Caches outlive the fix.** Clear them on deploy.
10. **An uncast datetime column goes out without `Z`** and the browser reads it as local time. Compare
    `information_schema.columns` (datetime, timestamp) with each model's casts, all models in one script.
11. **`subMonths()` overflows** (Carbon's default): 31 Dec minus a month is 1 Dec, so a "last three months"
    chart read Oct, Dec, Dec on the 31st. Use `subMonthsNoOverflow()` unless the date is a `startOfMonth()`.
12. **One display format for timestamps**, from one helper (`DD/MM/YYYY hh:mm:ss A`), never
    `toLocaleString()`, whose format follows the browser's language.
13. **Why nobody noticed:** a 3-hour shift only touches the edges of a day or month (3 orders in 2,093 in
    one month), and when every report shares it they agree with each other. Cross-checking two screens
    shows nothing; checking against the raw database does.
14. **A mobile app that sends local time without its offset.** Dart's `DateTime.now().toIso8601String()` gives
    `2026-11-09T03:01:45`, no `Z`, no `+03:00`; the API reads it as UTC, so an order placed at 03:02 reads
    06:01 (NICE, 09/11/2026). The same app sent the expense time as a bare day, which became 00:00 UTC, 03:00 in
    Kampala, and sorted above a later expense. Check-in was right, because someone had fixed that one endpoint
    after a bug; nobody checked the others. When the app touches dates, list EVERY date field it sends on every
    write endpoint, create one record per field at a known clock time, and read it back on the web. The app's
    fix is one helper (`t.toUtc().toIso8601String()`) used everywhere. Fields validated `before_or_equal:now`
    refuse such times outright (they land 3 hours in the future), which is how the trouble usually shows first.
15. **A form's default date frozen when the file loaded.** `const defaultValues = { date: new Date(), ... }` at
    module level runs once, the first time the module is imported, and react-hook-form reads `defaultValues` at
    mount, so every later "Create" offers that first moment (a form opened at 03:13 offered 02:53, and only
    picking another date then "Now" showed the right time). Make it a function, `makeDefaultValues()`, called
    when the form mounts. **Do not sweep for it with grep**: that grep found eight forms and missed three that
    wrote `moment().toDate()` (the user found the survey form offering 03:04 at 03:11, the same day). Parse the
    files instead: walk each file's TypeScript syntax tree and report any `new Date()`, `Date.now()`, `moment()` or
    `dayjs()` that is not inside a function (NICE's `scripts/find-load-time-dates.cjs`, 60 lines, `npm run
    check:dates`, exits 1 on a hit). It also catches a frozen `z.date().max(new Date())` and a calendar `maxDate`.
    Testing it is a trap too: with a create dialog the module only loads when the dialog first opens, so "load the
    page at a fixed clock, open the form" passes on the broken code. Open the form, close it, move the clock
    (Playwright `page.clock.setFixedTime`), open it again, and prove the test fails on the old code.

16. **Carbon 3's `diffIn*` is signed.** `now()->diffInMinutes($createdAt)` is NEGATIVE for a past `$createdAt` on
    Carbon 3 (Laravel 11+), so NICE's "code older than 10 minutes" test was never true and password reset codes
    never expired. Compare moments instead (`$createdAt->lt(now()->subMinutes(10))`), or take `abs()` when you
    really want a distance. Grep every `diffIn` and read which way round it is.
17. **Forty display formats.** Dates were shown as "October 15th 2026", `LLL` (which printed "12:00 AM" on a plan's
    day), "Aug 22, 2026", `toLocaleString()`... Two helpers only: a moment as `DD/MM/YYYY hh:mm:ss A`, a day as
    `DD/MM/YYYY`, and which one comes from the column's kind, not from the field's name (`bc_order_date` is a day,
    `order_date` a moment: a name-based rule got it wrong). Date pickers show the same `dd/mm/yy`.

18. **A `dateTime` column with a `date` cast, and readers taking the UTC day.** NICE's days off were stored right
    (the first moment of the Kampala day in UTC, "24 Nov" = `2026-11-23 21:00:00`) and read wrong everywhere: the
    `date` cast, a list sent as raw text with no `Z`, `whereDate`, `DATE()`, `substr(.., 0, 10)`, `toDateString()`,
    and a Kampala Carbon bound unconverted in 18 copied blocks. Older rows at `00:00` UTC hid it for months. Fix the
    READERS: one model scope and one helper that take any input and compare by business day, every copy pointed at
    them, the list sent with its `Z`, a command to move old rows to the first moment (dry run first), and remove the
    guard test's exemption for that column.
19. **The reverse: a calendar `DATE` column compared with a UTC moment.** `bc_postingDate >= '2026-10-31 21:00:00'`
    counts the 31st's invoices in November. A calendar date takes a business day (`'2026-11-01'`). Make the guard test
    fail on it (a UTC `21:00:00`/`20:59:59` bound to a `DATE` column), and prove it by planting one.

16. **A Flutter app doing its own business-day maths.** MRDRS's device-side reports cut DHIS2 months with
    `DateTime(year, month, 1)` (20 Nov 2026, found in review). The fix is not a fixed-offset helper on the device (an
    agent proposed that twice and the owner refused it, 29 Nov 2026): **the device stores and sends UTC instants,
    always a date and time (a date of birth too), and shows and picks them in the user's own time zone (`toLocal()`)**;
    figures cut by business day or month are computed on the server, in its business timezone. A wrong clock (not a
    zone) gets a banner. Detail:
    [../flutter/flutter-offline-desktop-and-mobile.md](../flutter/flutter-offline-desktop-and-mobile.md) §3.
17. **An agent planned a sync API without the session pin** (MRDRS, 20 Nov 2026): the project's
    `config/database.php` had no `timezone` key and every synced table used `timestamps()`; the agent wrote a whole
    plan before reading this note, and the user had to remind it. Trap 7 applies to **every** Laravel + MySQL
    project you open, including one somebody else started: check `config/database.php` on day one.

18. **Records made offline get the SYNC time as their creation time.** The app sent `created_at`, but the API's
    validation and `$fillable` did not accept it, so Laravel stamped the moment the record arrived, and the next pull
    wrote that time back onto every device (MRDRS, found 20 Nov 2026 before go-live: a patient registered at 8 am and
    synced at 3 pm read "created 3 pm"). The same code compared the device's edit time with the server's receive time
    to decide which edit wins. **An offline record carries four times**, each with one meaning: `created_at` (made on
    the device, accepted by the server, never changed), `edited_at` (last edit on a device; newest edit wins compares
    these), `synced_at` (first reached the server), `updated_at` (the server's last change, the pull cursor). Clamp
    device times more than a few minutes in the future to the server's time and log it; count reports by `created_at`
    or the event's own time, never by sync time. Detail:
    [../flutter/flutter-offline-desktop-and-mobile.md](../flutter/flutter-offline-desktop-and-mobile.md) §3.

19. **Seeded and demo data dated in the future** (Letshego, 1 Dec 2026, found on the phone against the test server).
    Seeders built times as "today at a random hour" (9 am to 5 pm, and in UTC: `now()->setTime(...)` is the server's
    zone) and "a lead 1 to 40 hours after the capture". Seeded on a Tuesday morning, the app said "Lead since Wed",
    lists said "Today 6:34 pm" at 1:52 pm, and History left the steps out (it rightly shows nothing after now), so the
    demo looked broken. **Every seeded time is clamped to now** (`->min(now()->subMinutes(5))`, or a small
    `notAfterNow()` helper), and one Pest test seeds at a fixed `Carbon::setTestNow` morning and asserts that nothing is
    dated after it (it fails without the clamp). Times "relative to the seed" also go stale: a demo seeded on Monday
    is a week old next Monday, so reseed before a demo, never hand-date rows.

## 4. How to check a whole app

0. **Start from the migrations** (the user's method, 09/11/2026, and the right one): list every `date`,
   `dateTime`/`datetime` (PHP is case-insensitive, so match both) and `timestamp` column, then for each column read
   the model's cast, the validation, the queries, what each client SENDS for it (JSON `Date`, `toISOString()`,
   `moment().format()` with offset, or a naive string), and how the web SHOWS it. Classify each as a moment, a day
   stored as a moment, or a calendar date. Fixing screens one complaint at a time misses the rest; the inventory does
   not. NICE's is in its timezone guide, section 13a (54 columns).

1. **Snapshot the reports first** (golden master: save each report's JSON, compare after a change).
2. **A guard test with `DB::pretend()` (seconds, runs in CI forever).** Call every GET route without route
   parameters, with each date style the screens send, inside `DB::pretend(fn () => ...)`, and hook
   `DB::connection()->beforeExecuting(fn ($sql, $bindings) => ...)`. Pretend builds every query and hands the
   SQL and bindings to the hook but executes nothing, so it needs no schema, no data, and takes ~2 seconds
   for ~150 routes. Fail on:
   - a `DateTimeInterface` binding whose offset is not 0, or a string ending `00:00:00`/`23:59:59`, against a
     UTC column (read the column from the SQL in front of the placeholder);
   - a raw ISO string (`/^\d{4}-\d{2}-\d{2}T/`) in any binding: a request value handed to SQL unparsed;
   - `whereDate`/`whereYear`/`whereMonth` on a UTC column (in SQLite they compile to
     `strftime('%Y-%m-%d', "col") >= cast(? as text)`);
   - a UTC Carbon at exactly `00:00:00`/`23:59:59` against a UTC column: the UTC day
     (`Carbon::parse('2026-07-15')`, `now()->startOfDay()`, `Carbon::create(2026, 7, 1)`). A business day in
     UTC+3 starts at `21:00:00` UTC, so a UTC midnight bound is almost never right. This one rule found a
     financial-year card and a map's one-day window that every other check had passed.
   Allow only named calendar-date columns, table-qualified when the name is generic (`date` only on the
   days-off table: another table had a datetime called `date`). Use `withoutMiddleware()`,
   `Sanctum::actingAs(new User)`, `Http::preventStrayRequests()`, `Cache::flush()` per call, and assert that
   most routes built at least one query, so the guard cannot pass by reaching nothing.
   **Prove the guard:** put the old code back (`git show HEAD:file > file`), run it, see it name each bug,
   restore.
3. **The same hook on real data (~1 hour on a production copy), before a release:** it reaches the
   queries that only run per row, which pretend cannot (pretend returns no rows).
4. **Send every required parameter.** A route that answers 422 builds no query and is silently skipped:
   NICE's maps and activity reports require `date_type`, and the first detector runs never reached them.
5. **Read your own diff tool's output critically.** `$actual[$path] ?? '(missing)'` reports every null as
   missing: thousands of false "changes" on NICE's maps until it used `array_key_exists`. And a report
   compared hours after its baseline moves by itself when its windows are relative to now.
6. **Static sweeps** (no runtime check sees these). Start with `Carbon::(now|today|create|parse)\(` with no
   timezone argument (the default "today" and rolling windows hide there), then:
   `(DATE|YEAR|MONTH|DATE_FORMAT)\(col` in raw SQL; `where(Date|Year|Month)\(`;
   `Carbon::parse($x)->startOfDay|endOfDay|format('Y-m-d')` with no timezone argument (a UTC Carbon snapped
   to the UTC day looks right when bound); `substr((string) $x->col, 0, 10)`.
7. **Writes:** find every `Carbon::now($businessTz)` in a file that also creates/updates; prove it never
   reaches a datetime column.
8. **Uncast columns:** one script over every model: the `datetime`/`timestamp` columns from
   `information_schema.columns` that `$model->hasCast()` and `getDates()` do not cover. Each one goes to the
   browser without `Z` and shows 3 hours early (NICE: `failed_jobs.failed_at`, the queues screen).
9. **The database session:** through the app, `select @@session.time_zone` must say `+00:00` (the pin, trap 7). On
   each server, `timedatectl` and `select @@global.time_zone, @@system_time_zone`: a non-UTC server means rows written
   before the pin were stored in that zone; move them once when the pin first ships.
10. **Tally, do not trust:** pin the clock to a day that has data (`Carbon::setTestNow`), call each dashboard
    figure and the list its link opens with the exact parameters the screen sends (a bare day in the link
    becomes `00:00:00.000` / `23:59:59.999` business time as ISO), and compare. Do it on the 1st, a middle day
    and the last day with data. Then tally cards against each other (the Yearly card's current year = the
    Monthly card's months; pin the clock AFTER the last data, or a "whole month" card counts days a "to
    today" card does not). NICE: 33 of 33 matched, and the Monthly/Yearly tally found the Yearly SPLY bug.
11. **Every date edge in a test:** the 31st (month overflow), 1 July (a financial year), 29 February.
12. Fix, then rerun until only calendar-date columns remain, the snapshots move only at the edges, and the
    tests pass on both MySQL and the SQLite test database (`CONVERT_TZ` is MySQL-only: give the helper a
    SQLite branch).

## 5. Mistakes the agent made on NICE (do not repeat them)

Each of these cost a round of the user's time. They are about method, not dates.

1. **Claiming "none left" from a partial search.** "0 `whereDate` remain" was true only for the files the
   sweep had touched. Search the WHOLE `app/` before saying none, and show the command.
2. **A check that passes because it reached nothing.** The first detector never reached 8 endpoints: they
   answered 422 (a required `date_type`) or 500 (a `data_limit` read with no default). Count the routes that
   built queries and fail when most did not; send every required parameter.
3. **An allow-list wider than the truth.** `date` was allowed as a calendar column everywhere; one table's
   `date` was a datetime. Table-qualify generic names, and check the migration and the data.
4. **Excluding routes by name** ("skip anything with sync/export") hid real lists. Exclude nothing you have
   not read.
5. **Trusting a recorded decision was implemented.** The 16/10 docs said every card's SPLY was "same dates
   last year"; the Yearly card never changed. Read the code behind a claim; a tally (section 4, step 10)
   catches it.
6. **Misreading tool output.** `| tail` makes `$?` the exit code of tail, not of `tsc`: capture
   `cmd > out.txt; echo $?`. `??` in a diff script turned nulls into "missing". A stale `.actual.json` from an
   earlier run looked like a fresh result. Read raw output before believing a summary.
7. **Shell quoting on Windows.** Bash heredocs through the agent's tool stripped `\\` from PHP namespaces and
   regexes, and an apostrophe in a comment broke `node -e '...'`. Write scripts to a file with the editor
   tool and run the file.
8. **Bulk edits that change line endings.** Splitting on `\n` and inserting a line left CRLF files mixed.
   Detect the file's ending and keep it; check with `file <path>`.
9. **A negative test assertion that was wrong.** "SPLY must not be last year's whole window" failed on
   correct code, because that window is also the previous year's Actual. Assert what distinguishes old
   from new (here: how many times the window is queried), and prove the test by putting the old code back.
10. **New UI that did not match the existing UI.** A custom hover came out as a dark box in light mode, unlike
    the Highcharts hover beside it. Copy the look of the closest existing component (colours, border, light
    and dark), and say plainly when a screen change has not been seen in a browser.
11. **"Lint clean" without a linter.** `next lint` is gone in Next 16 and the repo had no ESLint config, so
    there was nothing to run; say so, and check unused imports another way, instead of reporting it clean.
12. **Checking that a cast exists, not which cast.** The cast sweep looked for datetime columns with no cast
    and passed `order_date`, which had one: `'date'`. A `date` cast on a datetime column sends the UTC day at
    midnight (an order at 01:15 in Kampala shows on the previous day) and feeds PHP the midnight value, so
    code that correctly converted each order to Kampala time still bucketed it on the wrong day. List every
    `date`/`date:` cast with its column type; only calendar-date columns may keep it.
13. **Not reading what the forms send.** Fixing how a date is shown is half the job: the order edit dialogs
    sent `order_date: moment().format()`, so every edit moved the order to the day of the edit. When a date
    field matters to reports, read the create AND edit payloads, and look in the data for records whose date
    jumped after creation.
14. **Answer "are you sure?" with a run, not a re-explanation.** When the user doubted that the old order
    number reused deleted numbers, the convincing answer was the old function copied from git, run on real
    data in a rolled-back transaction, printing the reused number. Keep that kind of proof script ready.

15. **A sweep for one name.** The frozen-default sweep looked for `const defaultValues` holding `new Date()`, so it
    missed the same bug written with `moment()` in three more forms, and the user found it the same afternoon
    ("did you check well or are you just rushing to finish?"). Search for the BEHAVIOUR (a clock read at load time),
    with a parser, not for the spelling you fixed first. Same for the display formats: list every `.format("...")`
    and `toLocale*` with its argument and group them, instead of fixing the screen in the screenshot.

16. **"Fixing" the storage against the rule.** When a day off picked as the 24th showed the 23rd, the agent changed
    the API to store `2026-11-24 00:00:00`, a calendar day in a `dateTime` column, against the house rule (UTC, a day
    as its first moment), and the user had to stop it: "the API must be standard... it's the clients that correct
    themselves". When a date reads wrong, check the rule first, then find the reader that breaks it; never bend the
    stored value to suit a broken reader.

17. **Overstating trap 7.** A `TIMESTAMP` is converted on write AND read, so written and read under the same zone it
    round-trips exactly, whatever the zone. The 3-hour error needs the write zone and the read zone to differ: a
    production copy (UTC) on a laptop whose MySQL runs on Kampala time, or a server migration. The agent told the user
    that Alpha and Letshego (no pin, laptop on Kampala time) "should read 3 hours late"; they were right and it was
    wrong: Alpha's `notifications.start_date` (`DATETIME`, written with `created_at`) matched on all 136 rows under the
    server's own zone and on none under `+00:00` (Elevate Pesa, 14/11/2026). Check with a `DATETIME` written at the
    same moment, read-only, before claiming either way. Then the agent swung the other way and called the pin
    "unnecessary" (the user removed it), until a read-only look at the production server showed Contabo on
    Europe/Berlin and the live site 1 to 2 hours late on every moved row; the pin came back as the standard the same
    day. Lesson: check the REAL servers (zone, one row read in both zones, a row created just now) before arguing for
    or against a setting; the laptop alone proves neither.

- **Mistake (MRDRS, 16/12/2026): fixing the display by moving the BUSINESS's days onto the device's clock.** An
  offline medical app had Kampala hard-coded as a fixed +3. Asked "what about someone using it in the UK", the agent
  put everything on the device's clock: times shown (right) but also the dashboard's today, the month in record
  numbers and calendar days on the wire (wrong: those are the facility's). A second opinion caught it; the fix gave
  each facility its own zone on the server, sent to the app and kept offline. Two more slips in the same pass: a
  second hard-coded `const k = 10800; // Kampala offset` sat in a chart the first sweep never opened (grep for the
  NUMBER, `10800`, `3 * 3600`, `hours: 3`, not only for zone names), and the DHIS2 report screens built their months
  with `DateTime(year, month, 1)` on the device all along. Lesson: before changing a time rule, list every place that
  turns a moment into a day or a day into moments (dashboards, reports, record numbers, calendar dates on the wire,
  charts) and say for each which of the three clocks it needs.

## 6. Ship it with docs

- The project's timezone guide: the rules, the column table, the helpers, the traps.
- A contract for the mobile app: send `Z` instants or bare dates, parse UTC, group by the business day.
- A deploy note: `cache:clear` after any date-logic change.

- A display convention for the web: one timestamp format from one helper (`DD/MM/YYYY hh:mm:ss A`).

NICE's versions: `nice-laravel-api-pase-two/docs/timezone-handling-guide.md` (sections 11 to 14),
`docs/dates-and-times-for-the-mobile-app.md`, and the web's `nice-next-js-phase-two/docs/display-conventions.md`.
Elevate Pesa's (applied 14/11/2026, a small app: 11 date columns): `pesa_back/docs/timezones.md` (rules, inventory,
the MySQL session pin and the Contabo proof), the guard adapted to MySQL (`date(\`col\`)` instead of SQLite's `strftime`), and the web's
`npm run check:dates` extended to Luxon's `DateTime.now()`.
