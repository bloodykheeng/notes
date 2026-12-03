# For GiftNest: lessons from Alpha, 12 Nov 2026 (money numbers in the wrong month and reused, loading and crash screens)

> **For:** GiftNest (`D:\coding\new wave\giftnest\giftnest-workspace`)
> **From:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`), written 12/11/2026
> **Status:** Open (rechecked 03/12/2026: the UTC month, "highest + 1" and the missing screens are all still there)

_Written in the Alpha workspace after Alpha fixed these, and moved here from Alpha's `notes-for-giftnest/` on 03/12/2026. Each finding was checked against GiftNest's code on 12/11/2026 (file and line given). GiftNest has no Google sign-in, so Alpha's Google finding does not apply. Work it the inbox way (`project-inbox/README.md`): run the checks, fix what holds with tests, mark it Resolved here, tick GiftNest's row in the README's "Who has done it", then move it into `done/` next to it (it stays there for reference). Alpha's code is at `D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace` (`A:` below)._

## 1. Money numbers: wrong month, and reused after a delete

- **UTC month.** `giftnest-laravel/app/Traits/HasReferenceNumber.php:95` builds the stem from `now()->format('mY')`,
  which is UTC. GiftNest's business timezone is Kampala (`config/app.php:96`, `app/Support/BusinessDate.php` exists),
  so a transaction, withdrawal or event made between 00:00 and 02:59 Kampala on the 1st takes **last month's** number.
- **Reused numbers.** Line 104 is "highest number still in the table + 1". Used by `Transaction` (TX), `WithdrawalRequest`
  (WR) and `Event`; events can be deleted (`routes/api.php:147`). Delete the newest of a month and the next record takes
  its number, so a receipt, an SMS or a payout that quoted it now points at a different record.
  `GeneratesSequentialCode.php:41` has the same "highest + 1".
- **Fix (copy Alpha's):** `A:\alpha-fund-laravel\app\Support\SerialCounter.php` `take()` (a `serial_counters` row per
  table + column + stem, locked, seeded from the highest existing number on first use, steps past numbers already used,
  never goes back) and `monthStem()` (`BusinessDate::today()`), the migration `2026_11_12_090000_create_serial_counters_table.php`,
  and `A:\alpha-fund-laravel\app\Traits\HasReferenceNumber.php`. Keep the unique index and the retry.
  Tests: `A:\alpha-fund-laravel\tests\Feature\SerialNumbersTest.php` (delete the newest; `travelTo` 22:00 UTC on
  30 Nov gives December's number; seeding; two series with the same stem). Doc: `A:\alpha-fund-laravel\docs\reference-numbers.md`.

## 2. A blank or broken screen instead of the page's shape

- No `loading.tsx` at all; 18 `<Suspense>` with no fallback; no `error.tsx` and no `global-error.tsx`. A click shows
  nothing until the server answers (the root layout reads `cookies()`, so every page is drawn on request), and a render
  crash is Next's bare "Application error" page.
- **Fix:** Alpha's `A:\alpha-fund-nextjs\components\common\PageSkeletons.tsx` (`DashboardPageSkeleton` picks the shape by
  address), a `loading.tsx` per portal, a fallback on every `<Suspense>`, `components/common/PageError.tsx` with
  `error.tsx`, `app/error.tsx` and `app/global-error.tsx` (own `<html>`, inline styles). Next 16.4's error props are
  `error: unknown` and `retry()`; read `node_modules/next/dist/docs/`. Doc: `A:\alpha-fund-nextjs\docs\loading-and-errors.md`.
  Specs: `A:\alpha-fund-nextjs\e2e\staff\crash-and-theme.spec.ts`, `page-loading-shapes.spec.ts` (production build only).

## 3. Extensions, translators and the dark flash

- `giftnest-nextjs/app/layout.tsx:80`: no `suppressHydrationWarning` on `<html>`/`<body>`, no `translate="no"` /
  `<meta name="google" content="notranslate">` (Google Translate crashes React with `removeChild` NotFoundError and can
  garble amounts).
- The layout reads the `theme` cookie (line 67) but `<html>` gets no `dark` class, `data-theme` or `color-scheme`, so dark
  users see white first. Alpha's `A:\alpha-fund-nextjs\app\layout.tsx` draws it on the server.

## 4. Smaller

- `next.config.ts:9-12`: `removeConsole` is commented out; if turned on, `{ exclude: ["error"] }`.
- Servers: check `APP_DEBUG=false`, `LOG_STACK=daily`, `LOG_DAILY_DAYS=30`, `LOG_LEVEL=warning` in the production `.env`
  (`.env.example` ships `APP_DEBUG=true`, `LOG_STACK=single`). Guide:
  `D:\coding\bloodykheeng projects\coding-notes\linux\laravel-production-logs-and-debug.md`.
- Rule for later: an exception that means "the rule said no" implements `Illuminate\Contracts\Debug\ShouldntReport`.
  GiftNest has no custom refusal exceptions today.

## Found later the same day (12 Nov 2026, evening)

Checked against GiftNest's code the same evening. Presence is mounted at the root and only read on the profile (no
list to freeze); no record pages, so no back-to-page issue; no raw ids or blue icons in dialogs.

- **A sign-out must end every tab.** `contexts/AuthContext.tsx` disconnects Echo in the tab that signs out, but
  another open tab of the same browser keeps its socket, so the person stays **Online** to everyone (and that tab keeps
  working until a request fails). Alpha's fix: one `BroadcastChannel("alpha-session")` in AuthContext; `endSession`
  posts `signed-out` from the same object that listens (a tab never hears itself), and a tab that hears it runs
  `endSession({ fromAnotherTab: true })` without posting again. Copy from `A:\alpha-fund-nextjs\contexts\AuthContext.tsx`.
- If a list ever shows presence (or anything live that is not in the row's data), pass `cellMemo={false}` on it:
  the shared `PrimeReactDataTable` defaults `cellMemo = true`, which freezes such cells.
