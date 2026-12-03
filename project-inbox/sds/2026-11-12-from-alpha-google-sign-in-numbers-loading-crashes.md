# For SDS: lessons from Alpha, 12 Nov 2026 (Google sign-in, numbers reused after a delete, loading and crash screens)

> **For:** SDS (`D:\coding\new wave\mops sds\sds new\sds-mops-workspace`)
> **From:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`), written 12/11/2026
> **Status:** Open (rechecked 03/12/2026: the Google sign-in hole, the codes and the screens are all still there)

_Written in the Alpha workspace after Alpha fixed these, and moved here from Alpha's `notes-for-sds/` on 03/12/2026. Each finding was checked against SDS's code on 12/11/2026 (file and line given). Work it the inbox way (`project-inbox/README.md`): run the checks, fix what holds with tests, mark it Resolved here, tick SDS's row in the README's "Who has done it", then move it into `done/` next to it (it stays there for reference). Alpha's code is at `D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace` (`A:` below)._

## 1. CRITICAL: Google sign-in believes the browser

- `sdstool-laravel/app/Http/Controllers/Api/V1/SocialAuthController.php` `login()` validates `provider_id` and `email`
  from the request body and signs in the user with that email. Nothing asks Google. Anyone can
  `POST /api/v1/auth/social-login {"provider":"google","provider_id":"x","email":"<an admin's address>"}` and receive
  that person's token: no password, no OTP, no Google. Alpha had the identical code and a forged request returned a
  Super Admin token on the local API.
- `sdstool-nextjs/app/google-bridge/GoogleBridgeClient.tsx:54` sends `provider_id: user.providerAccountId ?? user.email`.
- **Fix (copy Alpha's):**
  - API: `A:\alpha-fund-laravel\app\Services\GoogleIdToken.php` (asks Google's tokeninfo; accepts only our `aud`,
    Google's `iss`, unexpired, `email_verified`; fails closed), `SocialAuthController::login()` taking only `id_token`,
    `config/services.php` `google.client_id`, `GOOGLE_CLIENT_ID` in the API `.env` (same value as the Next app's).
  - Next: `lib/auth.ts` keeps `account.id_token` in the next-auth JWT (session `maxAge: 5 * 60`); the bridge posts only
    `{ id_token }`, signs next-auth out, then `login()` and a fresh load (SDS already calls `login()`; it uses
    `router.replace`, Alpha uses `loadAfreshAt("/dashboard")` so the next user never gets the last one's cached pages).
  - Tests: `A:\alpha-fund-laravel\tests\Feature\GoogleSignInTest.php` (the old forged request is refused; wrong
    `aud`/`iss`/expired/unverified refused; unknown address creates nobody; blank client id refuses all) and
    `A:\alpha-fund-nextjs\e2e\guest\google-sign-in.spec.ts`. Doc: `A:\alpha-fund-laravel\docs\google-sign-in.md`.
  - Deploy the API `.env` key with it, or every Google sign-in is refused (safe, but tell the users).
- Letshego already does this correctly (`letshego-laravel/app/Services/GoogleIdToken.php`).

## 2. Codes reused after a delete

- `sdstool-laravel/app/Traits/GeneratesSequentialCode.php:41` takes "highest code still in the table + 1". Used by
  `Question`, `ServiceDeliveryPoint`, `ServiceDeliveryPointType`, `Vote`; votes and SDP types can be deleted
  (`routes/api.php:445-446`, `:466`). Delete the newest and its code goes to the next one, so an export or printed report
  that quoted the old code now points at a different record.
- Lower risk than Alpha's (master data, no month in the code), but the same fix: a counter that never goes back.
  Alpha: `A:\alpha-fund-laravel\app\Support\SerialCounter.php` (`take()`: a `serial_counters` row per table + column +
  stem, locked, seeded from the highest existing code on first use, steps past codes already used) and the migration
  `2026_11_12_090000_create_serial_counters_table.php`. Tests to copy: `A:\alpha-fund-laravel\tests\Feature\SerialNumbersTest.php`
  (delete the newest, then the next code is not reused). Doc: `A:\alpha-fund-laravel\docs\reference-numbers.md`.

## 3. A blank or broken screen instead of the page's shape

- Only 2 `loading.tsx` (inspections); 31 `<Suspense>` with no fallback; no `error.tsx` and no `global-error.tsx`, so any
  render crash is Next's bare "Application error" page.
- **Fix:** Alpha's `A:\alpha-fund-nextjs\components\common\PageSkeletons.tsx` (`DashboardPageSkeleton` picks list /
  report / record / form shapes by address), `app/dashboard/@admin/loading.tsx`, a fallback on every `<Suspense>`,
  `components/common/PageError.tsx` with `error.tsx` per portal plus `app/error.tsx` and `app/global-error.tsx` (own
  `<html>`, inline styles). Next 16.4's error props are `error: unknown` and `retry()`, not `reset`; read
  `node_modules/next/dist/docs/` first. Doc: `A:\alpha-fund-nextjs\docs\loading-and-errors.md`. Specs:
  `A:\alpha-fund-nextjs\e2e\staff\crash-and-theme.spec.ts` (crash on purpose by answering an API list with the wrong
  shape) and `page-loading-shapes.spec.ts` (production build only; `next dev` does not prefetch loading states).

## 4. Extensions, translators and the dark flash

- `sdstool-nextjs/app/layout.tsx:75`: `<html>` and `<body>` have no `suppressHydrationWarning` (extensions add
  attributes, React reports hydration errors) and no `translate="no"` / `<meta name="google" content="notranslate">`
  (Google Translate rewrites text nodes and React crashes with `removeChild` NotFoundError).
- The layout already reads the `theme` cookie (line 58) but `<html>` gets no `dark` class, `data-theme` or
  `color-scheme` from it, so dark users see white until the client runs. Alpha's `A:\alpha-fund-nextjs\app\layout.tsx`
  draws it on the server.

## 5. Smaller

- `next.config.ts:6-9`: `removeConsole` is commented out. If it is turned on, use `{ exclude: ["error"] }` so production
  keeps error logs (Alpha's `next.config.ts`).
- Refusals as errors: SDS's two custom exceptions (`FormulaException`, `ScoringException`) look like real faults, so
  nothing to change unless one is a business refusal. Rule: an exception that means "the rule said no" implements
  `Illuminate\Contracts\Debug\ShouldntReport` (a `report()` returning false still logs). Alpha's `DeletePolicyTest`.
- Servers: check `APP_DEBUG=false`, `LOG_STACK=daily`, `LOG_DAILY_DAYS=30`, `LOG_LEVEL=warning` in the production
  `.env` (`.env.example` ships `APP_DEBUG=true`, `LOG_STACK=single`). Guide:
  `D:\coding\bloodykheeng projects\coding-notes\linux\laravel-production-logs-and-debug.md`.

## Found later the same day (12 Nov 2026, evening)

Checked against SDS's code the same evening. Presence is already mounted at the root (good).

- **A sign-out must end every tab.** `contexts/AuthContext.tsx` disconnects Echo in the tab that signs out, but
  another open tab of the same browser keeps its socket, so the person stays **Online** to everyone (and that tab keeps
  working until a request fails). Alpha's fix: one `BroadcastChannel("alpha-session")` in AuthContext; `endSession`
  posts `signed-out` from the same object that listens (a tab never hears itself), and a tab that hears it runs
  `endSession({ fromAnotherTab: true })` without posting again. Copy from `A:\alpha-fund-nextjs\contexts\AuthContext.tsx`.
- **The Online / Offline pill freezes.** `sdstool-nextjs/app/dashboard/users/RecordsList.tsx` reads `isOnline()` in a table cell, but the shared
  `PrimeReactDataTable` has `cellMemo = true`: PrimeReact redraws a cell only when its row's data changes, and presence
  is not row data, so the pill keeps its first value until the page changes. Fix: pass `cellMemo={false}` on that list
  (Alpha's `A:\alpha-fund-nextjs\app\dashboard\@admin\users\RecordsList.tsx`).
- **Test it like Alpha:** `A:\alpha-fund-nextjs\e2e\staff\online-presence.spec.ts`: staff watches the Users list in
  one browser context; another context signs in with two tabs (Online), signs out in one, and the other tab must land
  on sign-in while staff sees Offline. Alpha's version failed on the old code.
- **A raw id in a dialog.** `sdstool-nextjs/app/dashboard/faqs/RecordDetailsDialog.tsx:73` shows `#{selectedRecord?.id}`
  (a ULID means nothing to a reader). Drop it. Rule: details dialogs are plain label / value pairs with one status
  badge in the title; Alpha moved its 14 copies onto one shared piece, `A:\alpha-fund-nextjs\components\common\RecordDetails.tsx`.
- Nothing to do for "back returns to page 1": SDS opens records in dialogs, it has no record pages to come back from.
