# Building a Laravel + Next.js business app with an AI agent: the playbook

**For the AI agent reading this.** We are building (or extending) a back-office web app: a Laravel REST API and a
Next.js dashboard, staff plus (often) a client portal, with approvals, an audit trail, reports and realtime. This file
is **how we build**: the conventions every screen and endpoint follows, the traps already paid for, and how we work
together. Read it fully before writing code, then read the project's own `CLAUDE.md`, `AGENTS.md` and `docs/`: the
project's word beats this file where they differ.

**Read [who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md) first** (me, how I talk and decide, the bar, the
rules I keep repeating), and [letshego-field-sales-lessons.md](letshego-field-sales-lessons.md) for the newest worked
example and the corrections it took.

Worked example of everything below: the Alpha Fund system (`alpha-fund-laravel/docs/*.md`, `alpha-fund-nextjs/docs/`);
Letshego Field Sales (`letshego-workspace`) for the field-sales domain, dashboards and reports.
Sibling playbooks: [deploy-with-an-ai-agent.md](deploy-with-an-ai-agent.md), and patching servers in
[../security/patch-php-node-with-an-ai-agent.md](../security/patch-php-node-with-an-ai-agent.md).

**How to use it (for me).** In the project's workspace:

> Read `coding-notes/ai-agents/build-laravel-nextjs-app-with-an-ai-agent.md` and follow it. Then <the task>.

---

## 1. How we work

- **Facts before code.** Read the code, the docs and the data before proposing. Never guess a column, route, enum
  value or package API: grep for it. This Next.js and Laravel are newer than your training data: read
  `node_modules/next/dist/docs/` and Laravel Boost / the package's docs before writing their APIs.
- **Search online for current best practice** when unsure (a library's recommended pattern, a security default, a
  version's breaking change), and say what you found with links. Prefer the vendor's docs and release notes, then
  well-known maintainers; never a random blog alone.
- **The narrowest idiomatic fix, at the source.** No broad disables (`eslint-disable` for a file, `@ts-ignore`,
  `@phpstan-ignore`, baseline entries, `any` casts) to hide a symptom. Before launch, fix a bad design properly: no
  shims or compatibility layers.
- **Root cause before fix.** Reproduce (a test, a Playwright probe, a tinker query), find why, then fix. Prove the fix
  by making the test fail on the old code.
- **Every change is tested** (Pest on the API, Playwright on screens) and **documented** (`docs/`, the user manual,
  the e2e spec list). A doc nobody updates is worse than none.
- **Commit only when asked**, in the repo the change belongs to, with a message that says what and why for a person.
  No AI attribution trailers unless the user wants them.
- **Low-RAM PCs:** heavy checks one at a time (full test suites, `tsc`, a full browser run); lint changed files only.
  Run only the servers of the app you are working on, and stop the ones you started when done:
  [dev-pc-memory-and-servers.md](dev-pc-memory-and-servers.md) (16 GB, three apps, what froze VS Code).
  A full browser run against the local API makes it slow for the person using it: run it when they are away.
- **Ask before anything destructive** (dropping data, deleting files, force pushes, migrations on live data).
- **Brainstorm, then decide, then record.** A new module starts as a model in plain words, agreed before any table;
  a question gets your view and one recommendation; what I settle goes into the workspace's `docs/decisions.md`
  (date, decision, why in my words, where the detail lives) the same turn. A round of change gets a plan file.
- **One report means every instance.** When I point at a problem on one screen, find and fix the same problem on
  every screen before answering ("hope it's not in other places").
- **One project's lesson is checked in the others.** When a bug turns up while copying a pattern from another of my
  projects, the agent writes that project a note in coding-notes
  (`project-inbox/<project>/YYYY-MM-DD-from-<source>-<topic>.md`: where in its code, the effect, the fix used here,
  the test that proves it, any decision to make first) and changes nothing there. The agent working on the other
  project verifies each point in its own code, searches best practice, fixes what holds, marks the note **Resolved**
  (date, commits, what was decided, what did not apply), ticks its row in the inbox README, and moves the note into
  `project-inbox/<project>/done/`. Notes are never deleted: a later agent reads them and does not repeat the mistake. Full steps: [project-inbox/README.md](../project-inbox/README.md). NICE -> Alpha, 5 and 12 Nov 2026:
  the reference-number note found two real bugs. (Before 18 Nov 2026 these notes sat in `notes-for-<project>/`
  folders inside the writing project, where nobody in the other project saw them.)

## 2. Repos and folders

```
workspace/                  # its own repo: CLAUDE.md, handoffs, plans, security records
  app-laravel/              # API repo
    app/Enums/              # every fixed value (status, type, currency, method)
    app/Http/Controllers/Api/V1/   # thin: validate, authorize, call a service, return a resource
    app/Http/Resources/     # plain JsonResource; relations only on ?include=
    app/Models/             # casts, relations, snapshotSchema(), deleting events
    app/Services/           # all domain logic
    app/Support/            # small shared helpers (Money, SerialCounter, BusinessDate, DocumentLayout)
    app/Traits/             # Approvable, LoggableTrait, HasReferenceNumber
    database/migrations/    # one round, spaced timestamp per migration
    docs/                   # one file per topic (see 15)
    routes/api.php, routes/console.php (schedule)
  app-nextjs/
    app/(main)/  app/(auth)/  app/dashboard/@admin/  app/dashboard/@investor/   # route groups + parallel portals
    components/common/      # Skeletons, InfoHint, HelpPanel, dialogs
    components/dashboard/   # tables, filters, export, print, layout
    services/<domain>/      # axios calls per domain
    hooks/  lib/  lib/enums/ contexts/
    e2e/staff|investor|guest/   # Playwright, one rule per test
    docs/
```

Each repo has its own `CLAUDE.md` / `AGENTS.md` and `.claude/skills`; the workspace `CLAUDE.md` is the map.

## 3. Backend conventions (Laravel)

- **Allowed values go through `Rule::in([...])` or `Rule::enum(X::class)`, never the string `'in:'.implode(',', $list)`.**
  The string form splits on every comma, so a value that holds one ("Unplanned, with a plan") is refused as invalid
  while every other value works: NICE's dashboard links to two statuses failed with "The selected status is invalid"
  for days (10/11/2026). The same for any code that joins values with commas and splits them back (a survey's
  multi-select answer "Yes, sometimes"): keep them as an array, or as one row per value.
- **Keys:** ULID primary keys everywhere. A ULID is ordered by creation time, **not** a business number.
- **Human numbers** (account number, reference, serial) come from a **counter table** (`serial_counters`: stem,
  table_name, column_name, last_value) raised under a row lock (`SELECT ... FOR UPDATE`), plus a unique index on
  the column. The counter never goes back, so a deleted record's number is never reissued. Never `orderBy('id')`,
  never `count() + 1`, and not "highest used + 1" either: once the NEWEST record is deleted, highest + 1 gives its
  number to the next one (proven on NICE 05/11/2026; Alpha fixed 12/11/2026). Key the counter row by table, column
  and stem together when a stem holds free text (a product code can spell another series' stem). Tests: delete the
  newest and create one more (its number must not come back), and a clock at 22:00 UTC on the last day of a month. Month and year in a number are the
  business-timezone month, not `now()` in UTC. A backfill works the numbers out and sets the counters before it
  adds the column, so a record created during the deploy cannot take a backfilled number. Reference: NICE API
  `docs/reference-numbers.md`, Alpha API `docs/reference-numbers.md` and `tests/Feature/SerialNumbersTest.php`.
  *Why reuse matters when the column is unique anyway:* the database stays clean, but the number has already
  left it: notifications, prints, exports, emailed documents, WhatsApp, the audit trail. Reused, it points at a
  different record, and a delete-then-recreate looks like an edit. **A number, once anyone has seen it, means
  one record forever**; a unique index only guarantees one record at a time. A never-reused number leaves a
  visible gap that the audit trail explains, which is what auditors expect.
- **Fixed values are backed enums** cast on the model, stored as strings, mirrored in the frontend's `lib/enums`.
  Compare through the enum, never a hand-typed string; the migration comment lists the values and names the enum.
  Details and the traps: [enums-and-migrations.md](enums-and-migrations.md).
- **Money:** one base currency per ledger, nothing converts silently. Display at the currency's decimals (UGX 0,
  USD 2) through one helper (`Money::format` / `lib/money`); prices 4; units 2; exports keep the full number.
- **Time:** store and send UTC (`...Z`, the frontend sends `toISOString()`). The business timezone only for day
  boundaries, schedules and reports (`BusinessDate`); the viewer's clock only for display. A local midnight stored as
  21:00 the day before is correct: prove a timezone "bug" before fixing it. The full rules, the traps that reached
  production (Laravel binding a Carbon without converting its timezone, end dates dropping the last day,
  `whereDate`/`DATE()` on UTC columns) and how to check a whole app: [dates-and-timezones-with-an-ai-agent.md](dates-and-timezones-with-an-ai-agent.md).
- **Migrations:** each gets its own spaced timestamp (`090000`, `091000`), never consecutive seconds. Every column
  written out (no loops), related columns grouped under a one-line comment with blank lines between groups,
  explanations above the column ([enums-and-migrations.md](enums-and-migrations.md)). Foreign keys at
  the bottom with `foreign()`. Before go-live, edit the create migration (and roll it back on servers); after,
  forward migrations only. Delete policy: an owned child cascades, reference and audit rows restrict, set null only
  for disposable links; never orphan financial or KYC data.
- **Columns** carry no entity prefix (`issuers.name`, not `issuer_name`). Repeatable lists are child tables. A JSON
  column is suspect: ask whether it is a count you could GROUP BY or rows that deserve a table.
- **Editable data that other records depend on** (schedules, price lists, registers): one master copy edited directly,
  the facts that define what happened frozen on the records that use them, no versioned rows when a consumer already
  freezes: [master-copy-and-snapshots.md](master-copy-and-snapshots.md).
- **Files:** store disk-relative paths; delete through the model so `deleting` events remove the stored file; never
  bulk or cascade-delete file-bearing rows.
- **Derived facts are read, never stored** (Letshego: a client's stage from what they have, in one SQL `case` used by
  lists, filters and sorts). A state people enter and leave (dropped, reopened) is a **flag with its own history
  table** (who, when, why, the stage at that moment), not one more stage. A record's **History is read from the
  stored facts** (one `UNION ALL` of the event tables, paged in SQL, words built on the API), never a log kept twice.
- **Responses:** plain `JsonResource`; nest a relation only on `?include=` and make every list `include` what its
  dialogs read (no N+1, no lazy loading: strict mode is on in development).
- **Config:** `env()` only inside `config/` (servers cache config).
- **Static analysis:** Larastan level 5 against a baseline; new code adds no findings; when you remove code, remove
  its baseline entries.
- **Queues:** emails, notifications, approval fan-outs and PDFs run on the queue; OTP and onboarding mail send
  synchronously. A worker keeps the code it started with: restart it after changing a job, a mail or a template.
- **Spreadsheet uploads: measure, then send in pieces and process on the queue.** File size misleads: on NICE
  (05/11/2026) an 8,000-row sheet was 0.3 MB but took 12 s and 190 MB to read and 23 s and 240 MB to apply inside
  one request. So: the browser sends 1 MB pieces with a progress bar (no server body limit sees more); the API
  assembles them on a private disk, saves the upload as Reading and queues the read (progress counted on the
  upload row, every 500 rows); the apply is queued too (one transaction, so a running bar, not a fake count); a
  job's `failed()` puts the upload in Failed or back to Preview with the reason, never stuck. The page polls while
  Reading/Applying. **Remember the user's action, don't infer it from an intermediate status**: a fast queue went
  Preview -> Applied between two polls and the page never saw "Applying". Read with `setReadDataOnly(true)`.
  A sheet bounded small by its nature (one row per subcategory) can stay in the request; say why.

- **A business refusal is not an error: the exception implements `ShouldntReport`.** A rule doing its job (a check-in
  outside the radius, a closed visit) still answers 422 with its message, but must not reach `laravel.log` as an ERROR
  with a stack trace: NICE logged every refused check-in that way (89 MB, real errors buried, 12/11/2026). Note
  `report()` returning `false` does NOT stop it: Laravel then falls back to the default reporting. Test it with
  `Exceptions::fake()` + `assertNotReported()`. And production runs `APP_DEBUG=false` with daily logs
  (`LOG_STACK=daily`, `LOG_DAILY_DAYS=30`) from the first deploy:
  [../linux/laravel-production-logs-and-debug.md](../linux/laravel-production-logs-and-debug.md).
- **A closure only sees its `use` list.** A variable set outside and read inside a `function () use (...)` without
  being listed, or set inside and read after, is "Undefined variable" at run time only, and the editor reports it only
  for open files (NICE 12/11/2026: route bulk delete answered 500 for five days, `$routes` missing from the
  transaction closure's `use`; a search branch never ran because `empty($validatedData)` hid the same mistake). Keep a
  whole-app guard: a tokenizer script (NICE `scripts/check-closure-scope.php`) run by a unit test.

## 4. Approvals (maker / checker)

- One generic engine for every approvable module: **Draft → Pending Approval → Active**, workflows with ordered steps
  by role, value thresholds for senior steps, escalation on a business-hours clock.
- An edit to a live record is **deferred**: the record keeps its values, the proposal waits in the approval request;
  approval applies it, rejection restores the status it had. Child-only edits defer their payload too.
- **Every edit is blocked while a request is Pending** (API and UI).
- The maker never approves their own request. Deciding needs `approve`; seeing requests follows module permissions.
- The approval diff and the audit trail read the model's `snapshotSchema()` (labels, formats, which relations) and
  log through the trait's builders, never hand-built arrays. A frozen presentation is stored with the request.
- A new approvable module is added to the frontend module registry (labels, the record's deep link) in the same change.
- Seeders that create live data use `Model::withoutApprovals(fn () => ...)`, never a bare `$bypassApprovals = true`
  (a static stays on for the whole process: in tests every later edit skipped approval).

## 5. Roles, permissions, access

- Spatie roles and permissions. **Staff means "not the client role"** (`! hasRole('Investor')`), never a list of
  staff roles: a role added later must just work.
- Frontend: `proxy.ts` only classifies (public, client portal, staff). What a staff page needs comes from the sidebar
  menu entry's `permission`: the same entry hides the link and guards the page (`PageAccessGuard`). **The API is the
  security boundary**; the UI only mirrors it.
- Never run a "reset all roles" seeder on a live server: grant the one new permission in tinker.
- Data scoping: a client sees only their own accounts; book-wide reports check staff on the API as well.

## 6. Sessions, sign-in and the portals (a bug we paid for)

- When the server picks the portal (or any page) from a cookie, **sign-in and sign-out must load the page afresh**
  (`window.location.assign`), never `router.push`: Next's client cache served a Super Admin the investor portal the
  previous user had just left. Wipe anything kept per tab for the user (scroll, table pages) at both moments.
- A parallel slot's layout never exports `metadata`: Next resolves every slot's, so the other portal's title leaks.
  Choose the title in the parent layout from the same cookie.
- Signing out cancels in-flight queries and clears the session; sign-in clears the query cache before the new session.
- Login: email OTP second factor, reCAPTCHA v3, rate limits. Social sign-in through a bridge page.
- **Every inline rate limit names its counter**: `throttle:10,1,debt-prompts`, not `throttle:10,1`. Laravel keys an
  unnamed inline limit on the account (or the IP signed out), not the route, so all of them share one count: in
  Kheengz a vendor who had browsed more than 10 requests was refused a payment prompt, and storefront reads used up
  the IP's sign-ins (11 Dec 2026). Or use a named `RateLimiter::for`. Test it by making other requests first.
- **Social sign-in: the API never believes the browser.** Alpha's and SDS's `social-login` took `email` and
  `provider_id` from the request body and issued a token for whoever had that email: a forged POST with an admin's
  address got a Super Admin token, no password, no OTP (found 12 Nov 2026). The bridge sends only Google's `id_token`
  (kept in next-auth's JWT from `account.id_token`, session `maxAge` 5 minutes); the API checks it with Google
  (`aud` = our client id, `iss` Google, unexpired, `email_verified`), fails closed, and uses only the token's own
  `sub` and email. **Never create a user from a social sign-in.** Copy Letshego's or Alpha's `GoogleIdToken` +
  `GoogleSignInTest` (the old forged body must get 422). The API needs `GOOGLE_CLIENT_ID` too. Full code, tests and
  env: `nextjs/firebase-messaging-sw-and-nextauth-google.md` §2.
- **Every sign-in path finishes the same way**: AuthContext `login()` then a fresh load. Alpha's Google bridge only
  stored the cookie, so the app thought nobody was signed in: a three-item sidebar and an "N/A" profile while the data
  calls (reading the cookie) worked.
- **Grep a new project for both on day one**: `grep -rn "provider_id\|social" app/Http/Controllers` and read what the
  bridge posts.
- No platform user is created for a client until their account is approved (track the applicant by email).
- Full write-up: Alpha's `alpha-fund-nextjs/docs/switching-users-on-one-tab.md`.

## 7. Lists (every one)

- **Paginate everything**: default 5 rows, max 100; dropdowns search and page; exports walk all pages. No `all=true`.
- **State lives in the URL**: page, page size, search, filters, sort (`?sort=-created_at`), so a refresh or a shared
  link reopens the same view. Push with `{ scroll: false }` so paging keeps the reader's place.
- **3-state column sort**: ascending → descending → off (back to the default), on the API field name.
- **The default is newest first**: every index endpoint's default sort is `created_at desc` (then `id desc`), so "off"
  shows the record just made on top. Lookup lists people pick a name from stay A to Z. See
  [who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md) section 7.
- **Status chips** above the list with counts from the API (one `StatusCounts` query), and **one Filters button**
  opening one row form for every other filter (dates as `start_date` / `end_date` end to end); applied filters show
  as removable chips.
- **Loading = a shaped skeleton** (`isPending`), on record pages too (composed from the page's own blocks: header,
  figure cards, tabs, details, table, map, in its grid; Letshego `RecordSkeleton.tsx`), never one grey block, never bars bunched to the left of a table (one cell per column across the width, the toolbar,
  the View button, the pager), and never a spinner in an empty area, and **never the previous page's rows under new
  filters**. `placeholderData: keepPreviousData` is right only with `loading={isPending || isPlaceholderData}` drawing
  skeleton rows: the old rows never show, but the pager, the total and the status chips stay put (NICE, 17/11/2026:
  without it each page change dropped the total to 0 and redrew the pager and chips, which read as "paging is slow";
  43 lists fixed). Spinners are for saving and sending only. **TanStack Query v5's flags:** `isPending` = no data
  yet (first load), `isLoading` = `isPending && isFetching` (first load only), `isPlaceholderData` = the previous
  key's data shown while the new key loads, `isFetching` = any request (background refreshes too). So the skeleton
  test is `isPending || isPlaceholderData`; `isLoading` misses page changes and `isFetching` flashes on background
  refreshes. **Swap in skeleton ROWS, do not draw skeleton cells over the old rows:** PrimeReact's DataTable
  memoises a cell by its row (`cellMemo`), so the same rows never redraw and no skeleton shows (NICE 18/11/2026: 0 of
  92 samples during a 132 ms request). With `lazy` the pager reads `totalRecords`, so it stays put.
- **Invalidating a list's key reloads every query under it, the open dialog's own record too** (`["checks"]` covers
  `["checks", "by-id", 7]`). An effect that sets up the dialog when its record arrives (which step, the form's
  values) must do it once per record and only refresh the data on a reload: NICE's merchandising dialog jumped back
  to the first module after each save, only when the reload came back after the save's answer (17/11/2026; the full
  e2e run caught it, a lone run passed). Keep the opened id in a `useRef`; in the spec, wait for that reload's
  response and assert the dialog did not move.
- **One Export** per list or report: Excel, CSV and Print from the same rows, with **typed cells** (real dates and
  numbers, never formatted text).
- **A new list is born with the house kit, not added on review**: the project's filter drawer (on NICE the shared
  Sell-out Filters: channel, region, territory, route, in step with the top bar's Global Filters), an **Export all**
  that walks every page with the filters and search applied and shows them before the download, and the API
  honouring the same filters in the list, its counts, the rows a count opens, and the export. On NICE (05/11/2026)
  the user had to ask for all of these on the new schedule page; also: actions belong to the tab they act on
  (upload/template under Uploads, not above every tab), and a help (?) sits beside the heading it explains.
- **A tab the URL can open, the URL must follow.** If `?tab=fulfilment` opens a tab, clicking another tab writes it
  back (and drops one-shot params such as `&status=` that only the opening link meant). Otherwise a refresh or a
  copied link lands on the wrong tab: on NICE (05/11/2026) the user arrived from a home card and the address said
  `?tab=fulfilment` on every tab. When the page is keyed by its query (to reset on a new link), write with
  `window.history.replaceState`, not `router.replace`, or every click starts the page again. Spec: click, assert
  `toHaveURL`, reload, assert the tab.
- **A list's whole state is in its address: filters, page, rows per page, search, sort, view** (NICE visits maps,
  23/12/2026: every reload went back to today with nothing picked, the page and the search gone, and a link could
  not show someone the same map). The page passes its query down and keys the screen by it
  (`key={searchParamsKey(query)}`, so the sidebar's plain link starts fresh); the screen builds its first state from
  the query; every change is written back in place with `window.history.replaceState` (NICE `lib/urlState.ts`:
  `replaceUrlQuery`, `listStateFromQuery` / `listStateToQuery`, `pickedFromQuery`...). Picked records go as `id:name`
  so the chips show names on a reload without a fetch; leave defaults out. A page from a link past the end follows
  the API's last page. **Dates keep their time on the business clock** (a bare day only for a whole day; see
  [dates-and-timezones-with-an-ai-agent.md](dates-and-timezones-with-an-ai-agent.md) trap 6a: the first try cut
  "1 pm on the 2nd to the end of the 3rd" to two midnights). Keep reading the old link formats (`channels=3,5`). A
  "sync from the global filters" effect that runs on open must not wipe what the address brought. Dashboards with a
  filter per chart keep those per tab (sessionStorage, restored after the first render so server and browser
  agree) instead of a 37-chart address. Spec: open a link with everything in it, change page and search, reload,
  assert the same and the request the API got; the sidebar link opens it plain. On NICE all 47 lists, reports and
  maps (and 36 charts) were done in one pass with a script after a count (23/12/2026): do it once, everywhere, not screen by screen.
- **A map shows only the people it was asked for.** While another page or filter loads, keep the map mounted (its
  place and zoom), draw none of the last page's pins (they belong to other people), and show the loading card on
  the map; the list beside it shows skeletons. Leaving the old pins up until the answer came was rejected (NICE,
  23/12/2026).
- Tables inside a page keep their page and size for the tab (`useTablePaging`, sessionStorage).
- **No hidden default filters.** A list with no filter in the URL shows everyone; any narrowing is a visible,
  removable chip. Letshego's pipeline hid dropped clients by default with nothing showing and the user thought a
  client was lost (10/11/2026). Rows in a special state stay in the list with a tag (a red "Dropped").
  View buttons (`All | Waiting | Open`) put All first as the empty value; what needs attention is reached by a link
  that carries its filter (`/orders?view=waiting`, a bell notice to `/refunds?view=owed`) and a count on the button
  (`Waiting (3)`). Kheengz broke this on four lists in one month (Orders on Waiting, Refunds on To send, Money on
  Owing, Notifications on an in-memory Unread) though this rule was here (10/12/2026): grep every `getParam("view")`
  and `useState` filter for an empty value that narrows.
- **Back returns to the list where it was left** (page, filters, search, sort): each list saves its address as it
  changes (sessionStorage, per tab) and record pages' back buttons and the breadcrumb read it (Letshego
  `lib/listReturn.ts`, `useListReturn(path)`); the first paint uses the bare path so the markup matches the server.
  The sidebar opens a list fresh. Spec: open a record from page 3, press back, assert `page=3` in the URL.
- **No blank page between pages** (Next App Router): a `loading.tsx` per route segment (the dashboard's picks the shape
  by path; record routes their own) and a fallback on every `<Suspense>` (a bare one shows nothing while it waits), in
  the shape of the coming page. Letshego: `RecordSkeleton.tsx`, `app/dashboard/loading.tsx`. Prove it with `next build`.
  **The layout's own `<Suspense>` is the one that bites** (NICE, 12/11/2026): a sidebar calling `useSearchParams` makes
  everything inside the nearest boundary render in the browser only on prerendered pages; NICE's dashboard layout
  wrapped the whole frame in a bare `<Suspense>`, so every page's HTML was empty there and the screen stayed blank until
  the JavaScript ran. Give that boundary the frame plus the page's shape as its fallback; do not narrow it to the
  sidebar (the pages then render on the server, where Highcharts and other browser-only modules break `next build`).
- **The theme before the first paint:** prerendered pages cannot read the theme cookie, and a provider's `useEffect`
  applies it after hydration, so dark users see white first. An inline `<head>` script reads the cookie, sets
  `dark`/`light` on `<html>` (`suppressHydrationWarning` on `<html>`) and CREATES the UI library's theme `<link>` itself
  (Letshego's `THEME_SCRIPT`). Never let the script edit a `<link>` React rendered: React redraws `<head>`, warns
  "Encountered a script tag while rendering React component", and a theme switch later throws "removeChild ... at
  link". Never make the root layout read `cookies()` for it (every page turns dynamic). Nothing the server renders may
  depend on the theme (one fixed label on the toggle, colours through CSS `dark:`).
  **If the root layout already reads `cookies()`** (Alpha: theme and session, so every page is drawn on request), no
  script is needed: put `dark`/`light`, `data-theme` and `color-scheme` on `<html>` from the cookie on the server.
  Alpha had read the cookie and still sent `<html>` without the class (the provider added it after hydration): a white
  flash on every load until 12/11/2026. Check the HTML the server sends (`page.request.get(url)`), not the DOM.
- **A crash never shows the bare "Application error" screen** (Alpha had no error boundary at all until 12/11/2026):
  an `error.tsx` in each portal (it renders inside the portal's layout, so the sidebar stays and the user can go
  elsewhere), `app/error.tsx` for public pages, and `app/global-error.tsx` (it replaces the whole document: its own
  `<html>`/`<body>`, inline styles, no providers; a plain `<form action="/" method="get">` button to leave, since
  `<a>` and `location.assign` trip Next's lint rules and a client navigation runs through the broken app). One shared
  panel: what happened in plain words, Try again, Go to the start page, the `digest` as a reference. **Next 16.4's
  props are `error: unknown` and `retry()`**, not `reset()` with `Error & { digest }`: read
  `node_modules/next/dist/docs/01-app/03-api-reference/03-file-conventions/error.md`. Keep `console.error` in
  production (`removeConsole: { exclude: ["error"] }`): a bare `removeConsole: true` strips the crash's only trace.
- **Browser extensions and translators.** Extensions (Grammarly, ColorZilla, Scrnli) write attributes on `<html>` and
  `<body>` before React starts: `suppressHydrationWarning` on **both** tags (it ignores those tags' own attributes
  only; never put it deeper to quiet a real mismatch). A browser translator (Google Translate) replaces text nodes
  React still holds, and the next update throws "Failed to execute 'removeChild' on 'Node'" (a `NotFoundError`):
  `suppressHydrationWarning` does nothing for that. For a single-language app turn translation off
  (`<html translate="no">` + `<meta name="google" content="notranslate">`; a translator can also garble figures),
  and let the error panel recognise a `NotFoundError` and say "turn off translation for this site".
  **Why this is a Next.js problem too:** Next draws with React, and React has no fix (facebook/react#11538, open
  since 2017; Vercel's forum has the same crash on Next with Chrome's "Always translate"). Worse than the crash: React
  updates the original text node, not the translated copy, so a translated page can keep showing **old figures** after
  a filter or a live update, with no error. The workarounds (wrap text in `<span>`, patch `Node.prototype.removeChild`
  to swallow the error) stop the crash but not the stale text, and the patch hides real bugs.
  **When people need another language, translate in the app, never through the browser:** `next-intl` (the first
  library in Next's own guide, `node_modules/next/dist/docs/01-app/02-guides/internationalization.md`): our own
  Luganda/Swahili strings, a language switch, figures and names untouched. Letshego settled this with me on
  16/11/2026: translation stays off, next-intl if Letshego ever asks.
- **Never put a secret in a `NEXT_PUBLIC_` variable**: any one the code reads is compiled into the JavaScript every
  visitor downloads. A Reverb client needs only the app KEY, host, port and scheme; the app SECRET stays on the API.
  Alpha's web env files carried `NEXT_PUBLIC_REVERB_APP_SECRET` (12/11/2026): no code read it, so it was never
  shipped, but one careless reference would ship it. Delete such a line rather than rely on nobody using it.
- **A column most rows leave empty starts hidden** (`visible: false`; a plan's Description): it stays in the column
  menu and the export, and the row keeps its width for what is filled.
- **Filter words say what they do** ("Not dropped", not "Working"), and never reuse a word the same dialog already
  uses for something else ("Active" was the record status).
- Deep links: `?open_<thing>_id=` opens a record's dialog (approvals link to records this way).
- **Row buttons always in view**: the Actions column is pinned to the right (`frozen alignFrozen="right"`), its cell takes the row's colour, it is unpinned on phone cards, row tooltips open to the left, and columns nobody needs at a glance are `visible: false`. How and the CSS: [../nextjs/primereact-datatable-pinned-actions.md](../nextjs/primereact-datatable-pinned-actions.md).


- **Every paging table says how many records there are** ("Showing 1 to 5 of 755 records"): one shared constant
  (`paginatorTemplate` + `currentPageReportTemplate`) used by the standard table AND every raw `<DataTable paginator>`;
  NICE's upload preview and four other raw tables showed page numbers with no total (16/11/2026). Grep for raw
  DataTables with `paginator` and no report template when adding one.

## 8. Dialogs and forms

- **Record dialogs** use one hook (`useRecordDialog`): closing hides the dialog and keeps the record, so the content
  does not vanish mid-fade. Never null the record in `onHide`.
- **Details dialogs are calm**: a label/value grid, no hero stat boxes. Maximizable; sized for their content.
- **A dialog whose record is gone says so.** When its own record answers 404 (deleted, or replaced: NICE keeps only
  the uploader's latest preview, so a second upload deleted the one open in another tab), show "This ... is no longer
  there" and what to do, never empty pages or a dead download; and the API answers a missing model with a sentence
  (render `ModelNotFoundException` in `bootstrap/app.php`), never "No query results for model [App\Models\...] 3".
  Build them on one shared piece (Alpha's `components/common/RecordDetails.tsx`: `DetailsDialog` with the one status
  badge in the title, `DetailSection`, `DetailField`, `RecordAuditSection`) so a copied template cannot drift: Alpha
  had 14 dialogs copied from one old file with blue icons, the raw `#ULID` shown and two label styles.
- **A loading page or section has the content's shape**, never a centred spinner: the record page gets its own
  skeleton (title row, tabs, the card's pills and field grid), a table inside a section gets header + row bars.
- **Short facts together, long blocks across the whole row.** In a two-column details grid the short values (ids,
  names, dates, statuses) sit together first; anything long (a JSON payload, an exception and its stack trace, notes,
  a message body) takes the full row (`md:col-span-2`), all such blocks in the same box, a very long one scrolling in
  its box (`max-h-[28rem] overflow-auto`) instead of stretching the dialog. The box must stand out from the dialog in
  dark mode too (on PrimeReact's dark dialog, `gray-800`, use `gray-900`). NICE's failed job details put the exception
  in half the width beside Failed At while the payload had the whole row (12/11/2026, the user: "the payload has the
  full row, same to the exception"). Check every details dialog with a long block, not only the one reported.
- **A view is its own read-only screen, never the create form with its fields disabled** (web and mobile). A
  disabled form keeps the input boxes and the empty space of every field (an empty description box), and reads as
  "something I can type in". NICE's Flutter app did this for expenses and journey plans; the brief given to the app's
  agent (10/11/2026): one `DetailRow(label, value)` and one `DetailSection(title, children)`, reused by every view;
  forms only for create and edit.
- **An infinite list says where it is:** skeletons on the first load, "Showing 20 of 134" with a small spinner while
  more pages exist, "That's all: 134" at the end (from the API's `total`), pull to refresh back to page 1.
- **A details dialog reads the record first and the approval last**: what was asked for (the order, its items, the
  amounts, the metadata), then the approval timeline and the decision at the bottom, where the approver acts after
  reading. NICE put a pre-sale order's approval above its items and the user rejected it (09/11/2026, "someone needs
  to first see the order details and items"). Check every dialog that carries an approval, not only the one reported.
- **The sidebar is grouped**: a small heading over each group, related pages folded under one parent, children on a
  guide line with a dot, the menu with everything folded fitting a laptop screen. See
  [nextjs/dashboard-sidebar-groups.md](../nextjs/dashboard-sidebar-groups.md).
- **Form defaults are built when the form mounts**, never a module-level constant holding `new Date()` (it freezes at
  the first import; [dates note](dates-and-timezones-with-an-ai-agent.md), trap 15).
- **Forms**: react-hook-form + zod, in numbered sections; the API answers per field with the true reason and the form
  shows it on the field. A computed figure is read-only and computed on the API too (never trust a typed total).
- **Confirm** before anything final (post, decline, delete), inline in the same box or a confirm dialog.
- Destructive or approvable edits are blocked in the UI while pending, with the reason.
- Errors are handled globally (toasts from one handler); opt out per query with `meta.skipGlobalError`.
- Forward the AbortSignal to axios through the whole `QueryFunctionContext`; invalidate full query keys, the current
  detail key first.
- **A fixed-order form saved step by step** (NICE's merchandising modules, 05/11/2026): one row per run with a
  `<step>_saved_at` per step, so "what is next" is read from the data, never stored. The API enforces the order under
  `lockForUpdate` (two taps must not both pass "is it next"), refuses a step out of order or twice with a sentence
  that names the next one, and starting twice returns the same row (a phone retrying after a dropped connection). A
  reference value the person is judged against (a published price) is snapshotted when they first SEE it, not when
  they finish, or a change in between moves the goalposts. Name the answer columns as the questions they answer;
  null = not reached, never "No".

## 9. Help, text and look

- **Help** (`InfoHint`): `?` for how to do something, `i` for what a figure means, with its formula. Text as
  paragraphs, `- Term:` points and `> formula` lines; long help scrolls in its panel. In JSX, a multi-line help string
  is a JS string (`text={"a\n\nb"}`): a quoted attribute shows `\n` literally (lint rule blocks it).
- **Documents** (statements, reports, notes) read the same on screen, in print and as the PDF: one layout, fixed
  label slots (a missing value reads N/A in its slot, so nothing shifts), the PDF rendered from the same frozen data
  as the dialog. PDFs password-protected with something the holder knows, with a Copy button for it.
- **Chips** stay on one line (`whitespace-nowrap`); dates and figures do not wrap in table cells.
- Dark mode on every screen; brand colours from tokens; no plain blue links in a branded app.
- Scroll memory: a reload or Back returns to the same place on the page (`useScrollMemory` on the scrolling `main`).
- Copy for people: plain words, no internal names, no em dashes.
- **One timestamp format** from one helper (`formatDateTime()` → `23/08/2026 08:39:43 PM`) in every table,
  details view and print; never `toLocaleString()` (its format follows the browser's language: NICE had six
  formats for "Created At" across 78 files). Empty is `N/A`.
- **New UI copies the nearest existing component's look**, light and dark: a hand-made hover next to
  Highcharts ones must look like them (white, thin grey border, dark text in light mode). Check light mode
  as well as dark before calling it done.

- **Upload problems are written for the person fixing the sheet**: "Kind: what is wrong. What to do" ("Duplicate:
  this customer (CU...) is already on row 3 for this staff member (NS...). Keep one row per customer: tick all its visit
  days on that row, then delete this row"), and the upload dialog carries a guide: every problem with a small before /
  after table and the Excel steps (sort, filter), colour-coded like the counts, in a help panel with a max height that
  scrolls (never one paragraph, never covering the page). The user decides whether the system fixes a bad sheet or
  flags it; on NICE it flags (16/11/2026: "let them clean their sheet").
- **Read spreadsheets with the values Excel saved, never recalculating**: PhpSpreadsheet `toArray(null, true, ...)`
  recalculates every formula; a sheet of lookups ran a queued read past 15 minutes on NICE production. Read with
  `calculateFormulas: false` and take each formula cell's `getOldCalculatedValue()`, calculating only a formula saved
  without a value. Prove it by editing the lookup sheet inside the saved file (the saved values must still win).

## 10. Audit trail

- Every create, update, delete, approval decision, sign-in and send is logged (Spatie activitylog) with the causer,
  the subject, the outcome and a diff built from `snapshotSchema()`: what was **written**, not what was asked for.
  Every logged model declares a schema. The engine and how to upgrade an app that logs sentences:
  [audit-trail-with-snapshot-schemas.md](audit-trail-with-snapshot-schemas.md).
- Secrets never enter the log (passwords become `password_changed: true`).
- The audit screen filters by module, event, user and date, paginates, and exports.

## 11. Realtime (Reverb + Echo)

- Laravel Reverb with Sanctum-authorised private and presence channels; `laravel-echo` in `lib/echo.ts`.
- Broadcast **ids only**, after the database commit; the browser refetches through its query keys. One "ledger
  changed" style event per aggregate, and every screen showing derived data listens.
- **Such an event implements `ShouldRescue`**, or a save answers 500 after it is stored whenever Reverb is down; a `try` around
  `broadcast()` does not help: [../laravel/reverb-down-must-not-break-a-save.md](../laravel/reverb-down-must-not-break-a-save.md).
- Status changes that take time (an email queued → sent → failed) broadcast each step, the first one at the request.
- Disconnect Echo on sign-out (or the user lingers in presence lists).
- **Presence, three traps (Alpha, 12 Nov 2026):** mount the presence provider once at the root inside the auth
  context (it waits for a confirmed session), not in the portal layouts: pages outside them (an investor's
  `/select-account`) counted as offline. **A sign-out must end every tab** of that browser (a `BroadcastChannel`
  posted from the same object that listens, so a tab never hears itself): another open tab's socket kept the person
  online. And a PrimeReact table with `cellMemo` (on by default in our wrapper) redraws a cell only when its row
  changes, so an Online/Offline pill froze: `cellMemo={false}` on tables whose cells read live state, **or a second request**: SMS Portal's
  "remove" button was missing whenever its request answered after the rows (25 Dec 2026). The test had only looked after a
  save, when the rows are read again; open the page afresh with that request delayed (`page.route`). Test it with
  two browser contexts: one watches the list, the other signs in with two tabs and signs out of one.
- **Being seen is not a change:** `User::query()->whereKey($id)->update(['last_seen_at' => now()])` moves `updated_at` too, so
  "Last updated" followed every click. Use `->toBase()->update(...)`, and `User::withoutTimestamps(...)` for the sign-in
  stamp (SMS Portal, 25 Dec 2026; Letshego's `TouchLastSeen` has it).
- Servers: Reverb under Supervisor with `stopwaitsecs=10` (workers 3600), proxied by nginx; restart it with the
  workers on deploy.

## 12. Reports and dashboards

- Report filters, page and sort in the URL (`useReportParams`, page wrapped in `<Suspense>`); one Export.
- Dashboard: one chart wrapper (Highcharts), each chart a component fed by its card's query; every figure has its
  formula in help; currencies never added together.
- Book-wide reports are staff-only on the API.
- **Charts read at a glance and in full:** a short amount on each bar or column ("3K", "412.5M"), the full
  amount in the hover. A hover shows the period (and what a part-way period covers: "1st to today"), every
  series together (Actual, SPLY, Target) with full figures, and the change, red down / green up. Never the
  browser's `title` tooltip (late, unstyled, one line) and never a bare number without its currency.
- **Comparisons are like for like:** a period so far against last year to the same date, everywhere; when a
  rule like that is decided, check EVERY card actually follows it.
- **Tally before saying "it matches":** each dashboard figure against the list its link opens (same filters),
  and cards against each other, with the clock pinned to days that have data.
- Every list a dashboard links to must read the link's URL (filters, sort, dates) and accept every value the
  screen can send; give optional API parameters the screen's default (a missing `data_limit` was a 500).
- **Every figure opens its rows, through a small arrow at the card's corner, never the whole card** (NICE's
  `OpenLink`; Letshego `KpiCard`/`ChartCard` `href`). The link carries the page's period and place as the target
  list's own filters so the list counts exactly the same rows; add the API filter when it is missing (paid out,
  approved, rejected, withdrawn, dropped in these days). The arrows are **quiet**: shown on hover or keyboard focus,
  always on touch screens ("too many arrows, people lose concentration", 10/11/2026).
- **A figure's change explains itself in a hover card, never a bare `title=`** (NICE's dashboard hovers; Letshego
  `ChangeBadge`, 16/11/2026, "ours are weak"): on hover and keyboard focus, the period in words, what it is
  compared with ("Against the 16 days just before"), this period's figure in full (`UGX 133,912,000`, not `133.9M`),
  the other period's dates and figure, the change in its colour. A positioning tooltip that flips at the screen's
  edge (PrimeReact `Tooltip` with the card tokens, not its dark default), an `aria-label` that says the same, and
  it **stays while the pointer is on it** (`autoHide={false}`) so the figures can be copied.
- **Records that cover a period (plans, targets) get Active / Inactive AND a lifecycle rule** (Letshego, 16/11/2026,
  my "mixture of both"): Inactive stops one (not worked, frees what it held, out of "running" figures and of who is
  behind) but keeps it in the reports; delete only when Inactive **and not started** (a mistake); a started one is
  never deleted. "Current" means not over and Active. The refusal for a started one says so at once ("has started,
  so it is kept for the reports. Make it Inactive to stop it"), not "make it Inactive first", which would only refuse
  again.
- **A refused delete names what keeps the record** ("Mary has a loan request, so they are kept. Leave them
  Inactive."): check the referencing tables in the model's `deleting` hook before the foreign key refuses with a
  generic message.
- **Ticking rows: one selection, each action checks itself** (Letshego Users, after Elevate Pesa): when a list has
  more than Delete (Message, Delete), tick anyone in reach; Message goes to the ticked (or "Message everyone" with
  none); Delete with an Active row ticked warns and sends nothing. A list whose only bulk action is Delete ticks only
  the rows Delete can take, a greyed box saying why. Messaging people reuses the announcement form (one engine, a
  record of who read it), with the channels as ticks: bell always, push (on by default), email, SMS.
- **An app that sends SMS or email gives every person a By SMS and a By email switch** (NICE, 23/12/2026: the dev
  server texted a seeded admin's fake number 53 times in 14 days). On the profile and on the admin's Users form, both
  on by default, test accounts switched off; in-app, push and security messages (OTP, password reset) always go; a
  gateway's "200 but ERROR" counts as failed. How, with the tests:
  [laravel/sms-and-email-switches-per-person.md](../laravel/sms-and-email-switches-per-person.md).
- **No browser `title=` tooltips anywhere: one hover layer, Material style** (Letshego `HintLayer`, 16/11/2026): any
  element with `data-hint="..."` shows a small dark-grey label on hover and keyboard focus, placed and kept inside the
  screen by one document listener (event delegation, so table rows drawn later get it). PrimeReact's own tooltips get
  the same look in the global CSS. Trap: a PrimeReact `Tooltip` aimed at a CSS selector binds only to elements on the
  page when it mounts; mounted under a loading skeleton it never shows, and even mounted after the rows it misses the
  pointer moving straight from one target to the next (down a column of greyed checkboxes). Put `data-hint` on the
  cells instead (set after each draw) and let the one hover layer follow the pointer.
- **A shortcut gets its own small form, not the big one** ("an axe, not a bulldozer"): messaging ticked users is a
  short dialog (who, title, message, channels with counts, Send) that posts to the same announcement API.
- **Live counts are a coloured pill where the eye goes** (beside Filters, a glowing dot, clickable to filter), never a
  number at the end of a subtitle.
- **A report shows the records behind its figures** (the loans with their clients, switchable by what was counted),
  as the standard table with its own Export, beside the charts and the page's Export and print.
- A chosen period shows as chosen when the dialog reopens (Pick days highlights the matching quick pick); legends
  sit under charts in narrow cards; never show a figure the system does not compute.

- **Never `console.log` a whole TanStack Query result:** v5 results carry a `promise` created already rejected
  ("experimental_prefetchInRender feature flag is not enabled"; handled, harmless) and Node prints it with a stack on
  every render, flooding the dev terminal (NICE had 54). Log `.data` / `.status`; never enable the experimental flag
  to hide it.
- **`<Image>` declares the file's own width and height** (read the SVG/PNG), CSS sets the shown size; another ratio
  makes the browser resize one side and Next warns. The largest first paint is `loading="eager"` (`priority` is
  deprecated in Next 16); a `fill` image has `sizes`.

## 13. Packages

- Prefer what the project already uses; add a package only for a real need, after checking it is maintained, its
  licence, its size, and that it works with this Next/React/Laravel version. Pin through the lock file.
- Usual stack: Laravel (Sanctum, Reverb, Spatie permission + activitylog, Pest, Larastan, Pint, mPDF, Scramble),
  Next.js App Router (TanStack Query, react-hook-form + zod, PrimeReact + Tailwind 4, Highcharts, laravel-echo,
  next-auth for Google, Playwright).
- npm 11.19+ holds back packages' install scripts until approved: approve or deny them on the dev PC and commit,
  never on a server.

## 14. Testing

- **Tests never reach the outside world.** `Http::preventStrayRequests()` in `tests/TestCase.php`'s `setUp` fails any
  HTTP call a test did not fake, and `phpunit.xml` blanks every outward address (`STOREFRONT_REVALIDATE_URL`, webhook
  targets). Kheengz's suite passed for weeks only because a web app happened to run on :3000: a job posted to the
  developer's `.env` address, and with the web app stopped 7 tests failed (14 Dec 2026). Run the suite with the
  other servers stopped before trusting a green.
- **An audit greps the whole codebase for the pattern, not the files at hand.** Kheengz's search audit fixed four
  raw `like "%{$v}%"` searches and missed ten more; two of those returned everyone (a name matched the phone on no
  digits, `like '%%'`). Grep `'like', '%'` across `app/`, fix every hit with the shared helper, and add a test per
  kind of hit.
- **Loading states are proved on a production build, not `next dev`** (dev neither prerenders nor prefetches): build
  against the local API (`NEXT_PUBLIC_API_BASE_URL=... next build`, it writes beside `next dev`'s `.next/dev`), serve
  on another port beside the dev server, and give the spec an env flag so it skips otherwise. First load = block only
  `/_next/static/*.js` (CSS must still load; the inline theme script still runs) in a fresh context per page, with
  `serviceWorkers: "block"` (a push worker serves requests around `page.route`). Between pages = hold the
  navigation's RSC request only (let `next-router-prefetch` through) and `router.push`; release with
  `unrouteAll({ behavior: "ignoreErrors" })`. Expect "drawn by the server" for pages that read `searchParams`
  (dynamic) and "arrived at once" for pages prefetched whole: both are fine, an empty page area is not. Stopping a
  background `next start` via the task leaves the node process holding the port: stop it by its command line.
  **A local `next build` reads `.env.production`, the LIVE server's values**: the build would call the live API.
  Load the development values over it for the build and the server (`set -a; . ./.env.development; set +a`; shell
  variables beat env files), never edit the file. The local API's CORS list names only the dev port, so pages on
  :3001 load no profile and every staff page says "no access": answer CORS for :3001 inside the spec
  (`page.route` the API, `route.fetch()`, fulfil with the response plus `access-control-allow-origin`, swallow the
  error of a call still pending when the test ends), in a helper that does nothing on :3000 (Alpha
  `e2e/helpers/productionBuild.ts`).
- **The same e2e setup in every project** (Alpha, Letshego and NICE agree; copy it, do not invent): Playwright against
  the running `composer dev` + `npm run dev`, one worker, 180 s per test (first visits compile), projects per role
  with a setup project minting sessions through tinker and a teardown revoking them, `npm run e2e` / `e2e:ui`,
  **`trace: "retain-on-failure"`** (NICE had `"on-first-retry"` with `retries: 0`: no failed test ever kept a trace),
  `npx playwright show-trace test-results/<test>/trace.zip` to step through a failure.
- **One page-health helper, used by every spec that opens a page** (Alpha `e2e/helpers/pageHealth.ts`, extended on
  NICE): `watchPageHealth(page)` before the first `goto`, `expectOpensCleanly(page, path, problems)` after: no uncaught
  script error (`pageerror`: an uncaught error never reaches `console`; a console-only check missed "removeChild ...
  at link"), no API 5xx, no hydration / next/image / "script tag" warning. Add each warning you fix to its list.
- **No `waitForTimeout` to wait for the app** (Alpha's rule): wait for the thing (`toBeVisible`, `waitForResponse`,
  skeletons gone). An exception says why on its line (an animation before a screenshot; a cached prefetch sends nothing).
- **A failing test is diagnosed, not rerun** (Letshego, 16/11/2026: the agent reran a test in a loop, cut the output
  with `grep | tail` and called it "timing" until I stopped it). Read `test-results/<test>/error-context.md` and the
  screenshot, then MEASURE before changing anything: a throwaway probe spec that samples the DOM every 250 ms after
  the step (`scrollTop/scrollHeight`, a row count), and `page.on("requestfinished", r => r.timing())` to time every
  API call. Run the one test by line (`file.spec.ts:149`), then its neighbours. No rerun loops, no longer timeouts,
  no `waitForTimeout`, nothing called flaky or "cold server" without numbers. That probe found the real cause in two
  runs: a reload's last data landed at 24 s because the local API answered one call at a time (§16), so the 8 s
  scroll restore gave up. The product limit stayed; the machine was fixed.
- **A new spec's first run failing almost everywhere is usually the spec** (NICE, 17/11/2026: 8 of 9 failed in a 10-minute
  run of the whole file; the user asked why it took so long). Each error-context and screenshot named its own cause in
  minutes, and only one was about the app. The PrimeReact traps behind them: `getByLabel` on a Dropdown reaches its
  hidden input, which a click does not open (click the visible `.p-dropdown`); a figure rendered as `<a href>` is a
  `link`, not a `button`; **Escape inside a Dialog closes the Dialog too**, not just the open picker (close a
  MultiSelect with its trigger); a paginator moves to the new page at once, so "Showing 1 to" is gone while page 2
  loads (assert "Showing 6 to 10 of N"). Then run one test by line, look at its pictures, next test.
- **Before calling a test wrong, check what the app promised.** A second opinion (ChatGPT) said the reload test
  "demands scroll restoration the app doesn't promise"; `docs/decisions.md` showed I asked for it on 25/10/2026 and
  `docs/scroll-memory.md` documents it. The decisions log settles whether an assertion is a requirement; an outside
  reviewer cannot see it, so quote it back.
- **One run at a time:** each run's teardown revokes its sessions, so a second run started meanwhile signs the first
  out half way. Start the full suite in the background, keep working on docs, rerun failures after it ends.
- **Tell the person what a background process is before it runs, and why** ("a production build on 3001 beside your
  dev server on 3000, stopped after"): a stopped server's task reports a failure code (127), which read to the user as
  the app failing (NICE, 12/11/2026).

- **A report that builds every row in PHP does not survive growth** (NICE, 18/11/2026, the user: "what if the staff
  are many?"). Measure first with a ROLLED-BACK benchmark at the size the business will reach (seed in
  `DB::beginTransaction()`, time the service, `DB::rollBack()`): 80 staff for a month cost 2 s and 296 MB per request,
  7 s per list page, an export of 169 such requests. The fix is the database: one query for the rows with every filter
  in SQL, figures as a GROUP BY (then totals, count, sort and page from the grouped lines), list pages as COUNT +
  LIMIT. Then `EXPLAIN ANALYZE` each step and fix what it shows, not what you guess: no function or arithmetic on the
  indexed side of a comparison (compare raw UTC moments; NICE's list `plan_date` is its day's first moment, so "that
  day" is a range or an equality); "no row matches" is a NOT EXISTS (a LEFT JOIN anti-join passes when one of
  several candidates lacks the match); a composite index for each lookup. Check every version's totals against the
  first one: a faster wrong answer was the cost of one shortcut. **`ANALYZE TABLE` (and any DDL) commits the open
  transaction**: a benchmark that ran it left 2,400 plans, 84,000 rows and 33,600 visits in the local database
  (found because the next run seeded twice as much; removed by their exact timestamp). Read the rows back after a
  rolled-back benchmark.
- **API:** Pest feature tests per rule (`php artisan test --compact --filter=...`), Pint, Larastan. The full suite
  before committing a cross-cutting change. A test that only fails in the full run means shared state (a static, a
  cache): find it.
- **A table check that runs while the table is loading checks nothing.** Skeleton rows are rows: a spec that waited
  for "Showing 1 to" (the paginator still showed the old figures) read the skeleton cells, filtered out the blanks and
  passed with no row checked (NICE, 10/11/2026). Wait for the RESPONSE of the filtered request
  (`page.waitForResponse`, not `waitForRequest`), then for the skeletons to go (`tbody .p-skeleton` count 0), and
  assert there were rows (`length > 0`) before asserting what is in them.
- **Screens:** Playwright against the running local API and app with seeded data; specs in `e2e/staff|investor|guest`,
  one rule per test, sessions set by cookies from a helper; a screen change updates or adds its spec. Prove a spec by
  making it fail on the old code.
- **The agent drives the browser itself, every time.** A new screen is not reported done with "not seen in a
  browser": write its spec, run it against the local servers, save screenshots (light and dark) and LOOK at them.
  On NICE (05/11/2026) the screenshots caught a bug every other check had passed: an applied upload's history read
  "2 unchanged" because it was compared with the schedule it had just changed. Dark mode = the app's theme cookie
  and a reload (toggling the `dark` class from the spec skips PrimeReact's theme and shows false colours); set the
  cookie while NO app page is open (`goto("about:blank")` first) and assert `<html>` has the class before the
  picture: a page reloaded at the end of the light round wrote its own "light" cookie as it started and overwrote
  the dark one, so NICE's "dark" pictures came out light and passed (18/11/2026); wait for
  the table's loading text to go before the picture; a spec that writes names what it makes and deletes it in
  `afterAll`. Then run the WHOLE suite: a change to a shared list can break another screen's spec.
- `tsc --noEmit` clean, ESLint clean on changed files. Capture the real exit code (`cmd > out.txt; echo $?`,
  never `cmd | tail; echo $?`), and if the repo has no working linter, say so rather than "lint clean".
- **Whole-API guards with `DB::pretend()`:** call every GET route inside `DB::pretend()` with a
  `beforeExecuting` hook; queries are built and their bindings seen, nothing runs, no schema needed, seconds
  for 150 routes. Good for rules about what reaches SQL (timezones, raw request values) and for pinning a
  card's periods (`Carbon::setTestNow` + the bindings it sends). Assert most routes built a query, or the
  guard can pass by reaching nothing.
- **Prove every new test by putting the old code back** (copy the file aside, revert the hunk, run, restore). In
  PowerShell name both ends: `Copy-Item -LiteralPath $from -Destination $to`. `Copy-Item $backup -LiteralPath $file`
  binds `$backup` as the DESTINATION and copies the old file over the backup (NICE, 17/11/2026: the fix was lost and
  had to be re-applied). A change made by a script is safest proved with `git stash push -- <file>` and `git stash pop`.
  After restoring, `curl` the page: `next dev`'s watcher can miss a file copied back and keep serving the old
  version (Alpha, 12/11/2026: six specs failed on a fixed layout); a real content edit makes it recompile.
- **A crash on purpose, without test code in the app:** answer one API call with the wrong shape
  (`page.route(..., route.fulfill({ json: { data: { not: "a list" } } }))`) and assert the error panel inside the
  frame, then that its way out works.
- Test the calendar edges: the 31st, 1 January, the first day of the financial year, 29 February.

## 15. Documentation the repo keeps

`docs/` one topic per file, updated in the same change: access control, approvals, audit/snapshot schema, enums,
migrations ordering, reference numbers, pagination and exports, timezone handling, file storage, deployment,
environment setup, running locally, scroll memory, e2e testing, every serious bug's write-up (what, why, fix, rules,
test). The in-app user manual is updated with every user-visible change. Session handoffs in
`workspace/.claude/handoffs/`; plans in `.claude/plans/`; a `SECURITY-<date>.md` per server patch.

## 16. Running it

Local (never on a server): `php artisan serve`, `php artisan reverb:start --debug`, `php artisan queue:work`,
`php artisan schedule:work`, `npm run dev`.

**Local speed on Windows (Laragon), checked when pages feel slow or e2e loads time out** (Letshego, 16/11/2026):

- **PHP's built-in server (`php artisan serve`, `composer dev`) answers one request at a time on Windows**
  (`PHP_CLI_SERVER_WORKERS` is Linux/macOS only). A dashboard page firing 8 to 10 calls waits for them in a line.
  Servers (nginx + PHP-FPM) are not affected. If a page is still slow after the two fixes below, serve the API through
  Laragon's nginx/Apache instead.
- **Turn OPcache on for the CLI**, since that is what the built-in server runs: Laragon menu › PHP › Extensions ›
  `opcache` (writes `zend_extension=opcache`), and in php.ini `[opcache]` set `opcache.enable=1` and
  `opcache.enable_cli=1`. Save the file in the editor (an unsaved Notepad++ tab changes nothing), restart the stack,
  check `php -r 'var_dump(extension_loaded("Zend OPcache"), ini_get("opcache.enable_cli"));'`.
- **Never more than one `composer dev`.** Stopping an agent's background `composer dev` kills only its shell:
  `concurrently` and its `cmd` children (serve, `queue:listen`, `schedule:work`, `reverb:start`) keep running and
  restart each other. On Letshego six whole stacks had piled up (six servers on :8000, six queue listeners booting
  Laravel every 3 s, six schedulers), so `/up` took 0.7 to 1 s. After stopping them all and starting one, with
  OPcache: 50 to 120 ms (it was 300 to 450 ms with one stack and no OPcache), and the failing spec passed in 32 s
  instead of timing out. **OPcache alone, measured cleanly** (one spare `php -S` on another port, started from
  `public/` as `artisan serve` does, OPcache loaded only by `-d zend_extension=opcache -d opcache.enable_cli=1`):
  `/up` 352 ms without, 32 ms with. **The trap that fooled the agent first:** comparing `-d opcache.enable_cli=0`
  against `=1` while php.ini still loads the extension showed no difference, and it wrongly told me to revert php.ini;
  start the router from `public/` too, or every request is an error page answering in 3 ms.
- **`MAIL_HOST=127.0.0.1`, never `localhost`, on Windows**: localhost tries IPv6 (::1) first; Mailpit and most local
  servers listen on IPv4, and Windows retries the refused connection for about 2 s before falling back. Every OTP
  email (sent synchronously) cost 2,024 ms against 1 ms. Same for `DB_HOST`, Redis, anything local.
- **reCAPTCHA off locally means both halves blank**: the API's secret AND the web's site key. With only the secret
  blank, the browser still loaded Google's script and fetched a token on every sign-in (4 s, over 20 s on a slow
  line), and the e2e sign-ins timed out at random. Check and stop them all:

  ```powershell
  # what is running (expect one of each)
  Get-CimInstance Win32_Process -Filter "Name='php.exe'" | Select ProcessId, CommandLine
  # stop every stack: the shells first (they respawn children), then PHP (keeps the editor's PHP language server)
  Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" | ? { $_.CommandLine -match 'artisan|php' } | % { taskkill /PID $_.ProcessId /T /F }
  Get-CimInstance Win32_Process -Filter "Name='php.exe'" | ? { $_.CommandLine -notmatch 'language-server' } | % { Stop-Process -Id $_.ProcessId -Force }
  ```

- **"Stop everything" (the person is leaving, or moving to another project) is done in order and then proved**
  (NICE, 17/11/2026). The browser run first (its teardown revokes the e2e sessions; a run left going keeps
  Chromium and the dev server busy), then `composer dev`, then `npm run dev`. Stopping the tasks is not the proof:
  list what is left of `php.exe`, `node.exe` (`next dev`), `cmd.exe` (`concurrently`) and Playwright's Chromium by
  command line, stop any leftovers with the commands above, then check the ports:

  ```powershell
  foreach ($p in 8000,3000) { Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue }
  Invoke-WebRequest http://127.0.0.1:8000/up -TimeoutSec 3 -UseBasicParsing   # must be refused
  ```

  A listener whose `OwningProcess` is 0 is a socket Windows is still closing, not a server: the request decides
  ("actively refused" = stopped). Leave the editor's PHP language server alone. Then tell the person in one line
  what was stopped and what is left (a test run stopped half way has no result: say it needs a full run).

**Servers:** Supervisor (workers, Reverb), cron's `schedule:run` every minute, pm2 (Next.js), nginx; deploy and
patch through the sibling playbooks.
