# NICE: mistakes and lessons (field sales, Laravel + Next.js + a teammate's Flutter app)

**For the AI agent (or developer) working on NICE, or on any system where a phone app syncs work to an API.** NICE
(House of Plastics, Uganda) is a sell-in / sell-out field sales system: reps check in at shops, take orders, count
stock, check merchandising, and the dashboard reports it. Laravel 12 API, Next.js 16 dashboard (ours), Flutter app
(Marvin's; we joined his repo on 09/12/2026). The code and its docs: `D:\coding\new wave\nice phase two\nice-system-workspace`
(start with its `CLAUDE.md`, `DEPLOYMENT.md`, `.claude/handoffs/`). Read [who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md)
first; the offline sync rules from Letshego are in [../flutter/offline-field-app-lessons-letshego.md](../flutter/offline-field-app-lessons-letshego.md).

**Status:** started 09/12/2026 (lessons 1 to 12: the "orders stuck, server unreachable" complaints). Add to it.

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
| 8 | **Production and dev on one small PHP pool.** `pm.max_children = 5` for both APIs. | Requests queued at peak: timeouts, "unreachable". | Read the pool settings when "slow" complaints come; size it from worker memory (about 55 MB each here) and RAM. Raised to 30 on 09/12 (backup of `www.conf` first). |
| 9 | **Polling lists without limits.** 5,354 calls to the visit lists in 2 hours; list GETs with no timeout; whole responses printed. | Load on a small pool; slow phones. | Single-flight reads, a timeout on every request, refresh on events not on a timer, never print a whole response. |
| 10 | **Moving a folder VS Code has open.** `Move-Item` moved `.git` and the top-level files, then failed on locked files. | A repo split in two places. | Close VS Code (or clone fresh) before moving a repo. After any failed move, look at **both** folders before the next step; finish with a copy (`robocopy /E`), then check `git status`. |
| 11 | **Tool noise in a commit.** `flutter analyze` / opening the project rewrites `pubspec.lock` and the generated plugin files. | Unrelated changes in a fix commit. | `git restore pubspec.lock linux macos windows` before committing; commit only the files you changed. |
| 12 | **PowerShell commit messages.** `git commit -F -` with a here-string as an argument does not pipe it: git took the text as a path. | Nothing committed, a confusing error. | Write the message to a file in the scratchpad and `git commit -F <file>`. |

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
