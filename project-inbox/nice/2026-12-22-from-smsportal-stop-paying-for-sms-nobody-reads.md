# NICE pays for SMS alerts sent to a seeded number nobody reads

> **For:** NICE (`D:\coding\new wave\nice phase two\nice-system-workspace\nice-laravel-api-pase-two`)
> **From:** SMS Portal (`D:\coding\new wave\smsportal`), written 22/12/2026
> **Status:** Fixed in code (23/12/2026), stops once deployed to dev. Checked 23/12: the texts come from the **dev**
> server (`api.devnicetwo`, 53 SMS to `256770...` in 14 days, last 22/12 21:20), where John Doe's switch is on;
> production's John Doe was already off (no SMS in 40 days). The owner's decision: keep the seeded phones, give each
> person an SMS switch and an email switch (`allow_sms_notifications`, `allow_email_notifications`; in-app and push
> never stopped), and the migration switches John Doe and Jane Doe off on whichever server it runs. The nightly sync
> failures themselves: still to look at. NICE's record:
> `docs/change-requests/2026-12-23-visits-maps-pages-and-notification-channels.md` section 4.

**The problem.** NICE's server texts `256770000000` every night at about 21:00, 22:00, 00:00 and 00:20: "ALERT: Agent /
Price groups / Sellin transactions / Sellin credit memos sync failed". That is the phone of the **seeded account John Doe**
(`johndoe@gmail.com`, System Admin), so most likely nobody reads them. Each costs UGX 62 (MTN), about 250 a night and
7,500 a month, from the Raffsoft balance all our systems share. Farouk wants the SMS stopped on such accounts.

## Proof

- Raffsoft, Sent Messages and Balance Updates (Farouk's screenshots, 22 Dec 2026): these alerts on the nights from 1 to 8
  December, and charges to the same number at the same hours up to 22 December.
- `database/seeders/UsersTableSeeder.php:35` gives John Doe `256770000000`; the next account, Jane Doe, has
  `256700000001`.
- `app/Jobs/SyncAgentsJob.php:169`, `SyncPriceGroupsJob.php:169`, `SyncSellinTransactionsJob.php:171` and
  `SyncSellinCreditMemosJob.php:171` text the users they pick on every failure.
- `app/Jobs/SendSmsNotificationToUsersJob.php` already skips a user whose `allow_notifications` is false.

## Check first (read only, on NICE's server)

```php
User::whereIn('phone', ['256770000000', '256700000001'])->orWhere('email', 'like', '%doe@gmail.com')
    ->get(['id', 'name', 'email', 'phone', 'status', 'allow_notifications']);
```

Look for other made-up numbers too (`2567700000xx`, `2567000000xx`), and ask Farouk whether anybody signs in as John Doe.

## Fix

1. **Now:** set `allow_notifications` to false on those accounts. It also stops their emails and pushes if the other jobs
   read the same field: check. Better still, make them inactive if nobody uses them, **after** checking that a real System
   Admin remains. Their password is in the seeder, so on a live server they are also a way in.
2. **So it cannot come back:** seed those accounts with no phone and `allow_notifications` false, or not on a server at all.
3. **The real fault:** the four syncs have been failing every night for weeks. Read `result['message']` in the activity log
   and fix that. An alert that nobody acts on is only a cost.
4. **Say it once:** text on the first failure, then stay quiet until the sync works again. The email and the notice in the
   app can go on each time.

## Test that proves it

A user with `allow_notifications` false gets no SMS when a sync fails (`Http::fake`, `Http::assertNothingSent`), and a second
failure in a row sends none to anybody. On the server: no charge to `256770000000` in Raffsoft's Balance Updates the next
morning.
