> **For:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`)
> **From:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`), written 29/11/2026
> **Status:** Resolved in Alpha on 03/12/2026 (API `0c74639`, web `892fa1e`, `671b823`).
> Inbox rules: [../../README.md](../../README.md). Kept in `done/` for reference; never delete it.

> **Resolved in Alpha, 03/12/2026.** Checked first; what held:
> 1. **Next.js:** 16.4.2 to **16.4.6** with `eslint-config-next` (web `892fa1e`). `npm audit fix` (no `--force`): 30
>    advisories to 9. Left on purpose: `firebase` 12 to 13 (a major; Alpha does not use the flagged Firestore code),
>    `xlsx` (no npm fix; SheetJS ships from its own CDN), dev or unused copies (eslint's `brace-expansion`,
>    laravel-echo's optional `socket.io-client`). The two dependency changes wait for the owner.
> 2. **Rule 2, a list's From / To:** the web sends the UTC instants of the person's picked days (`dateRangeFilter()` in
>    `lib/dates.ts`, eleven lists, web `671b823`); the API uses them exactly (`BusinessDate::rangeStartUtc` /
>    `rangeEndUtc` on every `created_at` / `sent_at` list filter, API `0c74639`). Found on the way: the queues screen's
>    From / To answered **400** (the job lists had no date filter); both have it now. Tests `ListDateRangeFilterTest`,
>    `QueueJobsApiTest`.
> 3. Already right: reports (the scope picker sent instants, `ReportScope` used them), periods with no dates (business
>    zone, then UTC), the crons (`->timezone($businessTimezone)` on every schedule), no zone forced in the web.
> 4. **Did not apply, on purpose:** business-day data keeps bare business days: NAV / valuation days, compliance breach
>    days, statements and holdings (period, as of), the fund reports (`ResolvesReportDays`). A NAV day is the fund's day:
>    sent as an instant, a viewer in London picking 4 Dec would get Kampala's 5 Dec NAV. No Flutter app.
> 5. DB session: the sister note, resolved the same day (API `e74772f`).
> Docs `docs/timezone-handling.md` §5 and §7. Suite 960 passed, Larastan, tsc and ESLint clean.

# For Alpha: time zones done the owner's way, and the Next.js security upgrade (from Letshego, 29 Nov 2026)

_Written from the Letshego workspace for Alpha's agent. Alpha's code was scanned read-only on 29/11/2026
(section 3). Run the checks in section 4 first, apply what holds, then mark this file **Resolved**._

## 1. The rule (the owner's, 29 Nov 2026)

Read it in full in `coding-notes/ai-agents/dates-and-timezones-with-an-ai-agent.md` §1 (the table). In short:

1. **Always a date and time, never a bare date** (a date of birth too). Stored, sent and queried in **UTC**; the
   database session is UTC (`DB_TIMEZONE=+00:00`). **Nothing local (East Africa Time) is ever sent to the database.**
2. **A picker works in the person's local time; the frontend (web or app) converts the choice to UTC and sends
   UTC** (the first moment of the first day, the last moment of the last day, as picked). **The API uses those
   values directly** as the query's bounds. Results come back in UTC and **the UI shows them in the person's local
   time** (Luxon / `toLocal()`; Moment did it by itself). Export titles and file names: the person's local time.
3. **When no dates are sent** (dashboard cards and charts: Today, This month, month to date), **the API works out
   the period in `BUSINESS_TIMEZONE`** (from `.env`, not the zone the server is hosted in), **converts it to UTC, then
   queries**: the owner's exact figures. Grouping a chart by day, week or month: the business zone.
4. **What the server runs on its own** (crons, scheduled sends, nightly jobs): the business zone
   (`->timezone(config('app.business_timezone'))` on the schedule).
5. **No fixed-offset helper, no forced `Africa/Kampala`, no business-day maths on a device or in a browser.**

How Letshego applied it (29 Nov 2026), to copy from:
- Web `letshego-nextjs/lib/format.ts`: `onViewerClock` for every time shown; business days only for what is sent
  to the API as a business day.
- Web `letshego-nextjs/hooks/useReportScope.ts`: a picked range sent as UTC instants (`localMoment`); a preset as
  bare business days.
- API `letshego-laravel/app/Support/ReportScope.php`: instants used exactly; bare days or none read as
  `BUSINESS_TIMEZONE` days and converted to UTC.
- Web `letshego-nextjs/app/dashboard/(settings)/audit-trail/FiltersButton.tsx`: a list's From/To as UTC instants.

## 2. Next.js: the security upgrade

`next` 16.0.0 to 16.4.4 is affected by two advisories (`'use cache'` information disclosure across root params:
GHSA-mfr8-8qww-v76h, GHSA-vc7v-qv4w-wrv8; the dev server stops itself and says so). **Upgrade to the latest 16.4.x**
(16.4.6 on 29 Nov 2026) with `eslint-config-next` at the same version:

```
npm install next@latest eslint-config-next@latest --save-exact
npm audit fix            # the non-breaking ones only; never --force without reading what it changes
npx tsc --noEmit -p tsconfig.json && npx eslint <the project's folders>
```

Then the project's e2e for the screens most touched. Check `npm view next dist-tags` first: if a newer 16.4.x is out,
take that.

## 3. Where Alpha stands (scanned 29/11/2026)

- **Next.js: `alpha-fund-nextjs` is on 16.4.2: affected. Upgrade (section 2).**
- **DB session: not pinned** (`alpha-fund-laravel/config/database.php` has no `'timezone'`): see the open note
  `2026-11-14-from-elevate-pesa-mysql-utc-session-pin.md` beside this one, done first.
- Web: no zone forcing found by the scan; still check every picker (rule 2) and `docs/timezone-handling.md` against
  section 1.

## 4. Read-only checks first

- `grep -rn "setZone\|Africa/Kampala\|timeZone:" <web src>`: every hit is either a business day sent to the API
  (keep) or a time shown to a person (change to the viewer's clock).
- Every date picker: what does it send? A bare `YYYY-MM-DD` read by the API as a business day breaks rule 2; it
  must send the UTC instants of the person's pick.
- The API: date filters that turn an instant back into a business day (`dayOf(...)` on a filter value) break rule 2
  when the value came from a picker.
- Flutter: any helper that adds a fixed offset or builds "the business day" on the device breaks rule 5.
- `config/database.php`: `'timezone' => env('DB_TIMEZONE', '+00:00')` on `mysql` and `mariadb`.

## 5. When done

Mark this file **Resolved** at the top (date, commits, tests, what did not apply), **tick your row in
`project-inbox/README.md` ("Who has done it")**, then move this file into `done/` in this
folder, where it stays for reference (never delete it). Commit coding-notes.
