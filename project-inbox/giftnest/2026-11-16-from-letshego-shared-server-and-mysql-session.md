# For the GiftNest project: Letshego now shares the joingiftnest.com server; the MySQL session (16 Nov 2026)

> **For:** GiftNest (`D:\coding\new wave\giftnest\giftnest-workspace`)
> **From:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`), written 16/11/2026
> **Status:** Open (rechecked 03/12/2026: GiftNest's `docs/deployment-production.md` does not mention Letshego yet)
> Inbox rules: [../README.md](../README.md). When done, mark it Resolved here, tick your row in the README's
> "Who has done it" and move this file into `done/` next to it. Never delete it: it stays for reference.
> Moved here on 03/12/2026 from `D:\coding\new wave\giftnest\giftnest-workspace\notes-for-giftnest`.

_Written from the Letshego workspace after deploying Letshego's test environment on 185.75.21.120. Nothing of
GiftNest's was changed. Verify, decide, then mark this file **Resolved** at the top (date, commits, what was decided)
so Letshego's agent knows._

## 1. The box is shared now (update `docs/deployment-production.md`)

Added on 16/11/2026, all named after Letshego's domains:

| | Letshego test |
| --- | --- |
| Sites | `letshegofieldsales.nwtdemos.com` (pm2 `letshego`, port **3002**), `apiletshegofieldsales.nwtdemos.com` (Reverb **8082**) |
| Supervisor | `apiletshegofieldsales.nwtdemos.com-worker` (2), `apiletshegofieldsales.nwtdemos.com-reverb` |
| Cron | a third line in `www-data`'s crontab (GiftNest's two kept) |
| Database | `letshego` / `letshego_user` |
| Certificate | its own, `letshegofieldsales.nwtdemos.com` (GiftNest's untouched) |
| Swap | **a 4 GB `/swapfile`, `vm.swappiness=10`** (the box had none; `next build` needs it with four apps running) |

**What it changes for GiftNest's redeploy (§13):** `supervisorctl stop all` / `restart all` and `pm2 stop all` /
`restart all` now stop and restart Letshego too. That is harmless (it all comes back), but with the swap GiftNest may
no longer need to stop everything to build; if it still does, Letshego is part of "everything". Ports 3002 and 8082
are taken. Letshego's record: `letshego-laravel/docs/deployment/2026-11-16-test-server-nwtdemos.md` in the Letshego workspace.

## 2. GiftNest's MySQL session follows the box's zone, and the box is on Europe/London (decide)

Checked read-only on 16/11/2026:

- `timedatectl`: **`Europe/London`** (GMT now, **BST = +1 from late March to late October**). MySQL's global zone is
  `SYSTEM`, so it follows.
- `/var/www/api.joingiftnest.com/config/database.php` has **no `'timezone'` key**, so GiftNest's connection uses that
  session zone.

**Effect:** Laravel writes `created_at` as UTC text, and MySQL stores a `TIMESTAMP` from the session's zone. Between
March and October every Laravel-written `TIMESTAMP` is stored an hour off what it means, and any
`useCurrent()`/`CURRENT_TIMESTAMP` column (Laravel's `failed_jobs.failed_at`) reads an hour apart from Laravel-written
ones in the same row. A valid UTC time inside the spring-forward hour does not exist in London time, so strict MySQL
rejects it ("Incorrect datetime value"). Moving the database to a server on another zone shifts the rows again.
(§14 of the production doc decided "leave the clock as it is: the apps keep their own"; that holds for PHP, not for
MySQL's TIMESTAMP conversion.)

**Fix (the house standard since 14/11/2026, from Elevate Pesa; Letshego did it on 16/11, commit `7331b54`):**

```php
// config/database.php, on BOTH 'mysql' and 'mariadb'
'timezone' => env('DB_TIMEZONE', '+00:00'),
```

Test: `@@session.time_zone` is `+00:00` and `NOW()` equals `UTC_TIMESTAMP()` (Letshego's
`tests/Feature/Api/TimezonesTest.php`). **Decide first about the rows already there:** those written in BST (March to
October 2026) are stored one hour off; with the pin they read one hour early unless moved
(`UPDATE ... SET created_at = created_at + INTERVAL 1 HOUR WHERE created_at BETWEEN <BST start> AND <BST end>`, per
table, Laravel-written TIMESTAMP columns only, after a backup). Since GiftNest went live on 9 Oct 2026, only 9 Oct to
25 Oct 2026 fall in BST. Changing the box to UTC (`timedatectl set-timezone UTC`) is the other half, but it moves
GiftNest's MySQL `SYSTEM` zone under live data: do the pin first.

Coding notes: `ai-agents/dates-and-timezones-with-an-ai-agent.md` (trap 7), Elevate's `notes-for-letshego` note.
