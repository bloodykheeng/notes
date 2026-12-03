# For Letshego: lessons from Alpha, 12 Nov 2026 (numbers reused after a delete, crash screens, sign-out in every tab)

> **For:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`)
> **From:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`), written 12/11/2026
> **Status:** Resolved in Letshego on 16/11/2026 (details below). Moved to `done/` on 03/12/2026

> **Resolved in Letshego, 16/11/2026.** Every item was checked on Letshego's code first and held. Fixed and tested;
> commits on branch `farouk`, pushed 16/11/2026: `letshegoapi` `c95e8cc` (numbers), `6f6c018` (refusals out of the
> log, server checklist); `letshegofront` `7c7e205` (crash screens, translators, console), `5d9b502` (sign-out in
> every tab, the Now pill).
> Full Pest suite 223 passed, Larastan clean, tsc and ESLint clean, the touched Playwright specs pass. Decision row:
> Letshego workspace `docs/decisions.md`, 16 Nov 2026.
>
> 1. **Reused client number:** Alpha's `SerialCounter::take()` and `monthStem()`, migration
>    `2026_10_23_050000_create_serial_counters_table.php` (keyed table + column + stem; before `clients`, edited in
>    place: Letshego is still in development), `HasReferenceNumber` calls `take()`; unique index and retry kept.
>    Test `tests/Feature/Api/ReferenceNumbersTest.php` (3: delete the newest; 22:00 UTC on 30 Nov gives
>    `CL1220261`; starts from and steps past hand-written numbers). Proved: with "highest + 1" put back, the
>    delete test fails (CL1120262 handed out again). Doc rewritten: `docs/database/codes-and-identifiers.md` (it was SDS's
>    document copied whole). Two-series-same-stem test not copied: Letshego has one numbered series.
> 2. **Crash screens:** `components/common/PageError.tsx`, `app/dashboard/error.tsx`, `app/error.tsx`,
>    `app/global-error.tsx` (Letshego indigo). Spec `e2e/admin/crash-and-translation.spec.ts`. Doc:
>    `docs/dashboard-patterns.md` "Crash screens"; user manual "When a page cannot be shown".
> 3. **Translators, Suspense, console:** `translate="no"` and the notranslate meta in `app/layout.tsx` (`<body>`
>    already had `suppressHydrationWarning`, 10 Nov); every `<Suspense>` already had its page's shape (10 Nov);
>    `removeConsole: { exclude: ["error"] }` in production.
> 4. **Servers:** no server yet, so the `.env` checks are a checklist in `letshego-laravel/docs/platform/environment-setup.md`
>    §8. **Refusals:** Letshego did have one, `RecordInUseException` (an HttpException, never reported), and the
>    `restrict` foreign key's 409 was still reported with a full trace: now `dontReportWhen` in `bootstrap/app.php`,
>    test `tests/Feature/Api/ErrorReportingTest.php`.
> 5. **Evening items:** sign-out ends every tab (`BroadcastChannel("letshego-session")` in `contexts/AuthContext.tsx`);
>    `cellMemo={false}` on the users list; spec `e2e/admin/online-presence.spec.ts` (two tabs, sign out in one, the
>    other lands on sign-in, the admin sees Offline) passes with Reverb running.

_Written in the Alpha workspace after Alpha fixed these, and moved here from Alpha's `notes-for-letshego/` on 03/12/2026. Each finding was checked against Letshego's code on 12/11/2026 (file and line given). Work it the inbox way (`project-inbox/README.md`): run the checks, fix what holds with tests, mark it Resolved here, tick Letshego's row in the README's "Who has done it", then move it into `done/` next to it (it stays there for reference). Alpha's code is at `D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace` (`A:` below)._

## Already right in Letshego (nothing to do)

- **Google sign-in** checks Google's ID token (`app/Services/GoogleIdToken.php`), signs in existing accounts only, and
  the bridge calls `login()`. Alpha copied it back on 12 Nov.
- **Reference month** is Kampala's (`HasReferenceNumber.php:72`, `BusinessDate::timezone()`).
- `suppressHydrationWarning` on `<html>`, and the theme script runs before hydration.

## 1. A deleted newest client's number goes to the next client

- `app/Support/SerialCounter.php:37` is Alpha's old `next()`: "highest number still in the table + 1". `Client` uses it
  (`HasReferenceNumber.php:74`) and clients can be bulk-deleted (`routes/api.php:99`). Delete the newest client of the
  month and the next one takes its number, so anything that quoted it (a letter, an export, a loan file) now points at a
  different person. Alpha found the same with transactions (NICE spotted it).
- **Fix (copy Alpha's):** `A:\alpha-fund-laravel\app\Support\SerialCounter.php` `take()` and `monthStem()` (a
  `serial_counters` row per table + column + stem, locked, seeded from the highest existing number on first use, steps
  past numbers already used, never goes back), migration `2026_11_12_090000_create_serial_counters_table.php`, and the
  callers in `HasReferenceNumber`. Keep the unique index and the retry. Tests: `A:\alpha-fund-laravel\tests\Feature\SerialNumbersTest.php`
  (delete the newest, 22:00 UTC on a month's last day, seeding, two series with the same stem). Doc:
  `A:\alpha-fund-laravel\docs\reference-numbers.md`.

## 2. No crash screen

- No `error.tsx` anywhere and no `app/global-error.tsx`: a render crash is Next's bare "Application error" page.
- **Fix:** Alpha's `A:\alpha-fund-nextjs\components\common\PageError.tsx` (Try again, Go to the start page, the digest,
  a translator/extension message), `error.tsx` in the dashboard, `app/error.tsx`, `app/global-error.tsx` (own `<html>`,
  inline styles). Next 16.4's error props are `error: unknown` and `retry()`; read `node_modules/next/dist/docs/`.
  Spec to copy: `A:\alpha-fund-nextjs\e2e\staff\crash-and-theme.spec.ts`. Doc: `A:\alpha-fund-nextjs\docs\loading-and-errors.md`.

## 3. Translators, Suspense and the console

- `app/layout.tsx:58`: no `translate="no"` / `<meta name="google" content="notranslate">`. Google Translate rewrites
  text nodes and React crashes (`removeChild` NotFoundError) and can garble figures. `<body>` also needs
  `suppressHydrationWarning` (extensions write there too).
- 6 `<Suspense>` with no fallback: each should get its page's shape (Letshego's own loading skeletons).
- `next.config.ts:25` `removeConsole: process.env.NODE_ENV === "production"` strips `console.error` too, so production
  crashes leave nothing in the browser console. Use `{ exclude: ["error"] }`.

## 4. Servers

- Check `APP_DEBUG=false`, `LOG_STACK=daily`, `LOG_DAILY_DAYS=30`, `LOG_LEVEL=warning` in each production `.env`
  (`.env.example` ships `APP_DEBUG=true`, `LOG_STACK=single`). Guide:
  `D:\coding\bloodykheeng projects\coding-notes\linux\laravel-production-logs-and-debug.md`.
- Rule for later: an exception that means "the rule said no" (a refused delete, a stale edit) implements
  `Illuminate\Contracts\Debug\ShouldntReport`, so the log keeps only real faults. Letshego has no custom refusal
  exceptions today.

## Found later the same day (12 Nov 2026, evening)

Checked against Letshego's code the same evening. Presence is already mounted at the root, back-to-page is already
fixed (your own lesson), and no dialog shows a raw id or blue icons.

- **A sign-out must end every tab.** `contexts/AuthContext.tsx` disconnects Echo in the tab that signs out, but
  another open tab of the same browser keeps its socket, so the person stays **Online** to everyone (and that tab keeps
  working until a request fails). Alpha's fix: one `BroadcastChannel("alpha-session")` in AuthContext; `endSession`
  posts `signed-out` from the same object that listens (a tab never hears itself), and a tab that hears it runs
  `endSession({ fromAnotherTab: true })` without posting again. Copy from `A:\alpha-fund-nextjs\contexts\AuthContext.tsx`.
- **The Online / Offline pill freezes.** `letshego-nextjs/app/dashboard/users/UsersList.tsx:170` reads `isOnline()` in a table cell, but the shared
  `PrimeReactDataTable` has `cellMemo = true`: PrimeReact redraws a cell only when its row's data changes, and presence
  is not row data, so the pill keeps its first value until the page changes. Fix: pass `cellMemo={false}` on that list
  (Alpha's `A:\alpha-fund-nextjs\app\dashboard\@admin\users\RecordsList.tsx`).
- **Test it like Alpha:** `A:\alpha-fund-nextjs\e2e\staff\online-presence.spec.ts`: staff watches the Users list in
  one browser context; another context signs in with two tabs (Online), signs out in one, and the other tab must land
  on sign-in while staff sees Offline. Alpha's version failed on the old code.
