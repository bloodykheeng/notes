# NICE: mistakes and lessons (field sales, Laravel + Next.js + a teammate's Flutter app)

**For the AI agent (or developer) working on NICE, or on any system where a phone app syncs work to an API.** NICE
(House of Plastics, Uganda) is a sell-in / sell-out field sales system: reps check in at shops, take orders, count
stock, check merchandising, and the dashboard reports it. Laravel 12 API, Next.js 16 dashboard (ours), Flutter app
(Marvin's; we joined his repo on 09/12/2026). The code and its docs: `D:\coding\new wave\nice phase two\nice-system-workspace`
(start with its `CLAUDE.md`, `DEPLOYMENT.md`, `.claude/handoffs/`). Read [who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md)
first; the offline sync rules from Letshego are in [../flutter/offline-field-app-lessons-letshego.md](../flutter/offline-field-app-lessons-letshego.md).

**Status:** started 09/12/2026 (lessons 1 to 12: the "orders stuck, server unreachable" complaints; 13 to 21c: the
app's own code, read and fixed the same day, app `farouk` `289726f`; 22 to 24: our own mistakes). Add to it.

---

## 1. The 09/12 story in short

NICE's head of sales sent screenshots: timeouts, "server unreachable", "already has a transaction recorded", orders
that never sync, reps who cannot log out. The app developer's first answer was "the network (Airtel)". The server and
the audit trail said otherwise:

- The PHP-FPM pool (shared by production **and** dev) allowed **5** workers; it hit the limit at the busy moments.
- The API refused orders for a checked-out visit (correct) but **answered 500**. The app resends anything that got a
  5xx, so the same refused order went again at every sync **for weeks** (one dated 20/11 was still sent on 09/12, 27
  times that day; 90 to 154 refused orders a day in December), and it **held back every order queued after it**.
- The app put those orders on closed visits itself: **auto check-out** (3 h or 500 m away) used a `forceLocal` flag
  that skipped "send the visit's orders first", yet still sent the check-out to the server; a manual check-out did
  the same when the "is the server reachable" probe failed on a weak network.
- A 60 s client timeout does not cancel the request: the server saved the payment, the app resent it, and the API
  said "already has a transaction recorded".

## 2. The mistakes, and the rule now

| # | Mistake | What it cost | The rule now |
| --- | --- | --- | --- |
| 1 | **A refusal answered as a server fault.** Five controllers caught their own `ValidationException` and returned `500` with "Failed to create...". | A retry loop on every phone, for weeks; the queue behind it stuck; the "orders not syncing" complaint. | **A refusal is a 422 with the reason (`message`, `errors`), never a 5xx.** 5xx means "try again later" to every client. Never catch `ValidationException` to change its status; if you catch it to audit, return 422. Test that the refused case gets 422 (`RefusalAnswers422Test`). |
| 2 | **"The API is right, the app must fix it."** On 12/11 an agent saw 6 `sellout_order_creation_failed` entries, read the reason (visit checked out), and closed it as the app's problem. | Four more weeks of the loop. | **When blaming the other side, check what went over the wire: the status code, and what the client does with that code.** The check was right; the answer was wrong. Read the client's code for how it treats each status before deciding whose bug it is. |
| 3 | **"It's the network."** | A guess shown to the client as a cause. | **A cause needs a number from the logs**: nginx access log (status per endpoint per hour), PHP-FPM log (`max_children reached`), the audit trail (refusals per day, per person). Only then name the network, the server or the code. |
| 4 | **An escape flag that skips the safeguard.** `checkOut(forceLocal: true)` (auto check-out) skipped sending the visit's items first, but not the server call. | Orders stranded on closed visits, refused for ever. | **Automatic actions follow the same rules as manual ones.** A flag may change what happens on failure (close on the phone), never skip the step that keeps data safe. |
| 5 | **A gate that opens when the check fails.** "Block check-out while items wait, *if the server is reachable*": on a weak network the probe failed, the gate opened, and the check-out still went to the server. | Same as 4. | **A gate fails closed.** While anything for a visit waits, the check-out stays on the phone; the sync sends the items, then the check-out, in that order. |
| 6 | **One failure stops the whole queue.** `_sendOrders` returned `false` at the first error. | One refused order blocked every later order and the journey plans. | Refused (422) items go to "Needs attention" and the queue moves on; only a network/5xx failure pauses it. |
| 7 | **A client timeout taken as "not done".** | Duplicate payments refused ("already recorded"); reps confused. | The server may finish what the phone gave up on. **Send an idempotency key** (the phone's own id for the record) or treat "already recorded" as success. |
| 8 | **Production and dev on one small PHP pool.** `pm.max_children = 5` (the Ubuntu package default, never changed) for both APIs. | Requests queued at peak: timeouts, "unreachable" (`max_children reached` at 07:39 and 09:20 UTC on 09/12). | Read the pool settings when "slow" complaints come; size it from worker memory and RAM. Raised on production 09/12 to 30 (start 6, spare 4-10, `max_requests` 500), backup of `www.conf` first, `php-fpm8.4 -t`, reload. **What it costs:** worst case 30 x 55 MB = about 1.7 GB of 13.5 GB free (idle 0.2-0.6 GB); 6 cores are enough because requests mostly wait on MySQL; up to 30 DB connections (MySQL's `max_connections` not yet read: check it is well above); dev still shares production's workers (a pool per app is the better next step). How, for any project: [../nginx/php-fpm-pool-sizing.md](../nginx/php-fpm-pool-sizing.md); NICE's record: `DEPLOYMENT.md` section 10. |
| 9 | **Polling lists without limits.** 5,354 calls to the visit lists in 2 hours; list GETs with no timeout; whole responses printed. | Load on a small pool; slow phones. | Single-flight reads, a timeout on every request, refresh on events not on a timer, never print a whole response. |
| 10 | **Moving a folder VS Code has open.** `Move-Item` moved `.git` and the top-level files, then failed on locked files. | A repo split in two places. | Close VS Code (or clone fresh) before moving a repo. After any failed move, look at **both** folders before the next step; finish with a copy (`robocopy /E`), then check `git status`. |
| 11 | **Tool noise in a commit.** `flutter analyze` / opening the project rewrites `pubspec.lock` and the generated plugin files. | Unrelated changes in a fix commit. | `git restore pubspec.lock linux macos windows` before committing; commit only the files you changed. |
| 12 | **PowerShell commit messages.** `git commit -F -` with a here-string as an argument does not pipe it: git took the text as a path. | Nothing committed, a confusing error. | Write the message to a file in the scratchpad and `git commit -F <file>`. |

### The app itself (read on 09/12, written by a teammate's weaker agent: check its work, don't trust it)

| # | Mistake | What it cost | The rule now |
| --- | --- | --- | --- |
| 13 | **The server chosen by commenting lines** in `config.dart`. | One forgotten comment ships the reps a test-server build (or the reverse). | `--dart-define-from-file=env/<environment>.json`; a build without one opens on "This build has no server address" (Letshego's pattern). Commands in the app's README. |
| 14 | **Errors in black toasts** (`Fluttertoast`, 176 calls) that vanish in 2 s, with "Exception: " in the text. | Reps never read why something failed. | One `showAppToast` (MRDRS's pattern): light card, coloured icon, close button, stays while touched, errors 10 s; context-free through the MaterialApp's `scaffoldMessengerKey`, so providers can call it. |
| 15 | **Release builds signed with the debug key** of whoever's PC builds them. | Only that PC can ever ship an update; another PC's build forces an uninstall, which deletes unsent work on the phone. | Find out who signs before offering to build; move to a real keystore once, after every phone has synced. **Once people use the app daily, keep the key they already have.** 09/12/2026: I made a new release key (Letshego's way) and proved it on the S10 (old key over it `INSTALL_FAILED_UPDATE_INCOMPATIBLE`); the user overruled it: at Letshego nobody used the app yet, at NICE every rep would have to send everything and uninstall. The team key is a private copy of Marvin's debug keystore (his MacBook: `~/.android/debug.keystore`; received and proven the same evening: SHA-256 matched the reps' APK, valid to 2056, a build from our PC installed over his APK in place), read through `android/key.properties` by `build.gradle.kts` (release, and debug too, so test phones never need an uninstall between them). Weigh the people who must reinstall before proposing a new key; a new one only on a day there is a reinstall anyway (Play Store, a phone swap). The general rule: `android/app-signing-keep-the-key-people-have.md`. |
| 16 | **Payments sent with no timeout and no queue.** | On a weak network the screen spun, the rep tried again, the server had already saved it: "already has a transaction recorded". | A time limit on every request (one place: the HTTP client in `main.dart`); "already recorded" (one payment per order) is shown as "already paid", in green. |
| 17 | **Whole responses printed** on every list load. | Time and battery on reps' phones; noise when debugging. | Debug printing is off in release (`kReleaseMode`); never print a whole response. |
| 18 | **A paged list undone by a full download.** After every plan save, edit or approval, `fetchJourneyPlans()` downloaded every plan the person can see (no paging, customers and statuses with each) and put all of them in place of the 20-row page. | Slow saves; schedule lists mixed into "My plans". | After a write, reload page 1 of the list on screen. Before trusting "it paginates", search for every caller of the list's GET: a sync or a refresh may call it without `paginate`. |
| 19 | **Taps with no feedback.** 25 `GestureDetector`s give none; 85 `InkWell`s paint their ripple *under* the child, so a card with its own background hides it. | Reps tap again ("it didn't work"), which opens things twice. | One `Pressable` (`widgets/app_ui.dart`, fades while pressed, like TouchableOpacity) for every tap target. |
| 20 | **A sheet opened after a download.** The agent picker waited for the agent list, *then* opened: the first tap looked dead, the second opened a second sheet. Its sync button also cleared the picked agent on purpose. | "The agent goes away", two sheets. | Open at once with skeleton rows and fill in; a flag so a second tap never opens a second sheet; a refresh never clears what the person picked, and ignores taps while it runs. |
| 21a | **A spinner on the splash; then a splash that stood still.** | A generic start that says nothing about NICE. Then (09/12) a still picture on Android's launch screen, and a 16-frame animation that played 0.9 s and then sat on its last frame for the 4-5 s a debug start takes: "still the first splash is a static image, so boring". | The WHOLE logo (the user: "it doesn't write NICE House of Plastics"), the app's colours, never a bare mark. Android 12+ plays an animated VECTOR traced from the logo (`res/drawable/splash_animated.xml`, made by a marching-squares script from `assets/icons/nice-logo-base.png` and `nice-pane-*.png`): the logo fades and rises in, the four window panes pop in, then they bounce in turn with `repeatCount="infinite"`, so it moves for as long as the start takes. A vector costs nothing; frames cost a full bitmap each and stop. The first Flutter frame waits 0.7 s so a fast phone does not cut the pop-in off; Flutter draws the same logo at the same size (168 x 81dp) and place and carries the same bounce on, the name fading in under it. Launch screen always white (the app's own dark setting is not read yet); `values-night-v31` needed, or `values-night` wins over `values-v31`. Check by screenshots taken during a cold start, not by one look at the end. |
| 21b | **A toolchain left behind.** The app was on Flutter 3.35 with Gradle 8.14 / AGP 8.11 and packages two to five majors old; Flutter 3.50 refused to build it ("Gradle version lower than 9.3.1"). | Our PC could not build it; the reps' app ran on unmaintained packages. | Bring the project up to the latest Flutter and every package's latest major (the user's rule), not an old SDK to match it; write every step in the commit and the README so the teammate's PC follows. Steps and errors: [../flutter/flutter-build-troubleshooting.md](../flutter/flutter-build-troubleshooting.md) rows 15-18. The teammate must `flutter upgrade` before building. |
| 21c | **No network shown as an error.** With no signal every list showed a red "An Error Occurred... Server is unreachable"; opening the app offline waited on a sign-in check that could not answer. | Reps thought the app was broken, at the moments the app is designed for. | A bar on every screen while offline (connectivity_plus: offline = every result `none`), "No connection" in a calm card instead of the red error, and the saved sign-in accepted at once when there is no network. Check on the phone with `svc wifi disable; svc data disable`, then turn both back on. |
| 21 | **Work started inside `build()`.** The splash called `loadUserFromStorage()`, then `loadAgentVisits()` / `loadCustomerVisits()`, in build, under `Consumer`s of those same providers: each load notified, rebuilt the splash, loaded again. With no open visit each round was a server call. | A load loop for as long as the splash shows: the **5,354 calls to `/api/agent-visits` + `/api/customer-visits` in 2 hours** on 09/12 that looked like "polling". Worse when the server is slow (the splash shows longer), so it fed the timeouts. `main.dart` also loaded both at provider creation, before the token was read ("Unauthenticated" at every start). After the fix: one call each per cold start (counted in logcat). | Loads go in `initState` (or a provider), never in `build`. |

### Our own mistakes on 09/12 (so the next agent skips them)

| # | Mistake | What it cost | The rule now |
| --- | --- | --- | --- |
| 22 | **`dart format lib` on a teammate's repo.** The new formatter rewrote 134 files nobody had touched. | A review buried in 2,000 lines of layout. | Format only the files you changed (`dart format <file> ...`). To take it back out: restore files that differ from HEAD only by layout (compare with HEAD run through the formatter, line endings normalised); for files you really edited, `git merge-file --ours current formatted-HEAD HEAD` puts HEAD's layout back around your edits. **Analyze afterwards**: the merge broke one file. |
| 23 | **`git restore pubspec.lock` after a deliberate upgrade.** Lesson 11's habit threw away the upgraded lock. | A lock that no longer matched `pubspec.yaml`. | Restore the lock only when you did not mean to change packages. If it happened: `flutter pub get` resolves it again from `pubspec.yaml`; check the key versions. |
| 24 | **A speed change nobody needed.** A "preload" (`cacheExtent`) added to 19 lists, when the slow page was the network (23 s for one page, under 0.1 s in the app). | Changes to revert; the user's time. | Measure where the time goes (logcat timestamps) before changing anything. A slow network is not a bug in an infinite list: show skeleton cards while the next page comes. |

## 3. Habits that found it quickly

- **The audit trail's "Information submitted"** shows exactly what the app sent: the order's own date (20/11) told us
  how long it had been looping. Read the payload, not only the error.
- **Count per day and per person** before calling something a one-off ("today's problem" was every day).
- **Prove the test catches the bug:** stash the fix, run the test, see it fail with the real symptom (`received 500`),
  pop the fix.
- **Our own branch in a teammate's repo** (`farouk`, never his `wamoni2`); the mobile app sits in the workspace beside
  the API and the web, git-ignored by the workspace repo, as in Letshego.
- **Write it down as you go:** the handoff, `DEPLOYMENT.md`'s deploy log, the client issue sheet (one row per
  complaint in the client's words, "Fixed" only when live), and this note.
