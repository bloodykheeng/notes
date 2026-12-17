> **For:** NICE (`D:\coding\new wave\nice phase two\nice-system-workspace`)
> **From:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`), written 29/11/2026
> **Status:** Resolved in NICE on 17/12/2026, together with MRDRS's 16/12 note
> ([2026-12-16-from-mrdrs-fixed-plus-3-in-the-app-and-web.md](2026-12-16-from-mrdrs-fixed-plus-3-in-the-app-and-web.md):
> the business zone from the server in the API, web and app, whole-second day ends held by a test).
> Next.js: already on 16.4.6 (nothing to do). DB session: pinned. Pickers: NICE's pickers snap to the BUSINESS day
> (a documented NICE decision, API guide §11); their defaults stay on the viewer's clock. `VisitsByHourReportView`'s
> "Africa/Kampala" is only a fallback label for the zone the API reports.
> Inbox rules: [../README.md](../README.md). When done, mark it Resolved here, tick your row in the README's
> "Who has done it" and move this file into `done/` next to it. Never delete it: it stays for reference.

# For NICE: time zones done the owner's way, and the Next.js security upgrade (from Letshego, 29 Nov 2026)

_Written from the Letshego workspace for NICE's agent. NICE's code was scanned read-only on 29/11/2026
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

## 3. Where NICE stands (scanned 29/11/2026)

- Next.js: `nice-next-js-phase-two` is on **16.4.6**: nothing to do for the upgrade.
- DB session: pinned.
- Web: `components/admin-panel/reports/VisitsByHourReportView.tsx` forces `Africa/Kampala` (4 hits). A report
  grouped by hour with no picker is business-zone (rule 3, keep, but do it on the API); hours shown for a picked
  range follow rule 2. The e2e specs that mention Kampala (dates-everywhere, days-off-dates, form-defaults,
  schedule-day-frequency, schedule-day-map) check what they assert against the rule.
- NICE's dashboard cards with no picker (Sell-in this month, Sold today) are the model for rule 3: keep them.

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
