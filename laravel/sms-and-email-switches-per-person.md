# SMS and email switches on every person (any app that sends SMS or email)

**Rule for every project:** if an app sends SMS or email, each person has two switches, **By SMS** and **By email**,
on their own profile *and* on the admin's Users create/edit form. Build them with the first message the app sends,
not after the bill arrives.

Learnt on NICE (23/12/2026). The dev server texted a seeded admin's made-up number every night: 53 SMS in 14 days,
paid for and read by nobody. Production had one old all-or-nothing switch (`allow_notifications`) that only some
senders checked. Every SMS costs money, and so does an email over a paid relay (MS Graph, SES, Mailgun). A person
who never reads them, or a test account with fake details, should be switched off, not deleted and not given a
fake number to "fix" it.

**A switch nothing reads is worse than none** (SMS Portal, 25/12/2026): `allow_notifications` came over with the copied
foundation, stood on the profile as "Notifications to my devices", and no code looked at it. I asked "if I turn it off, do I
still get the reminders?", and the answer was yes. After copying a foundation, grep each setting for the code that **reads**
it. Show a switch only to people it stops something for, name it after what it stops ("Reminders by email"), and put it on
the profile, the Users form **and** the details window.

## What the switches stop, and what they never stop

| Switched off | Still goes |
| --- | --- |
| Work messages by SMS (approvals, orders, days off, sync failures) | In-app (the bell) and push: they cost nothing |
| Work messages by email (approvals, reports, sync failures) | **Security messages**, always, on every channel: a sign-in code (OTP), a password reset, a new account's details, "your profile was changed" |

Say both on the screen, under the two ticks: *"In-app and phone notifications always come. Sign-in codes and
password resets are always sent."* Without that line people switch SMS off and then think they will miss their OTP.

## How to build it (Laravel + Next.js, NICE's shape)

1. **Migration:** two booleans, `default(true)`, NOT NULL, each with a comment saying what it stops. If an old single
   switch exists, fill both from it in the same migration so nobody's choice changes. Switch off the seeded or test
   accounts with fake details in that migration (by email address), and keep their phone and email: put real details
   in later and tick the boxes back on.
2. **Model:** fillable, `boolean` casts, snapshot labels for the audit trail ("SMS notifications", "Email
   notifications"), and two scopes: `scopeReceivesSms()` / `scopeReceivesEmail()`. If an old app build still reads
   the old switch, keep it and derive it on `saving` (`sms || email`); never decide anything on it again.
3. **Every sender checks its own switch, in one place each:** the SMS job skips a person with SMS off and records it
   as *skipped* with the reason "SMS switched off"; the email job does the same; bulk senders add
   `->receivesSms()` / `->receivesEmail()` to their user query; scheduled reports email only `receivesEmail()`
   people. Grep every place that sends (`Mail::`, `Notification::`, the SMS trait, jobs, console commands) and the
   old switch's name, and check each one. Security senders deliberately do **not** check the switches: say so in a
   comment there.
4. **Store and update:** the switches come in as `"1"`/`"0"` from a multipart form, so read them with
   `filter_var(..., FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE)`, validate `nullable|boolean`, and **drop the
   ones that came back NULL** (not sent) before `create()` / `update()`. Otherwise a form or app build that does not
   send them writes NULL into a NOT NULL column (an error), or wipes the person's choice.
5. **Screens:** the profile (the person) and the Users create/edit form (the admin), the same two ticks and the same
   line underneath, both on for a new user. Optional, hidden-by-default "SMS" / "Email" columns on the Users list,
   the setting in the user's details dialog ("SMS and email", "SMS only", "Email only", "None (in-app and phone
   only)") and in the Users export.
6. **Sign-in answers** (login, check-login) return both switches, so a phone app can show them.

## Also count a refused SMS as failed

The SMS gateways we use answer **HTTP 200 even when they refuse** the message (no credit, bad sender id, invalid
number), with the refusal in the body (`ERROR: ...`, `Insufficient balance`). Checking only `$response->successful()`
records it as sent. Check the body too, and log and count a refusal as a failure:

```php
public static function smsGatewayRefused(string $answer): bool
{
    return (bool) preg_match('/^\W*(error|fail|failed|failure|invalid|denied|unauthori[sz]ed|insufficient|not sent)\b/i', $answer);
}

$sent = $response->successful() && ! self::smsGatewayRefused($response->body());
```

A queued job should throw when the send was refused, so it shows as failed (and retries) instead of succeeding.

## Tests to copy

- An SMS job with two people, one switched off: one HTTP call (`Http::assertSentCount(1)`), 1 sent, 1 skipped.
- A gateway answer of 200 with `ERROR` is logged as failed and the job fails; `SENT` is logged as sent.
- The email job skips a person with email off.
- The old switch is derived on save (`event('eloquent.saving: '.User::class, $user)`).
- Browser: the profile and the Users edit form show the ticks as stored, and the request sends both as `1`/`0`.

## Check on the live server, read-only, before and after

Count who got SMS in the last 30 to 40 days by recipient: test accounts and people with fake numbers show up at
once. On NICE that one query found the dev server's nightly texts.

NICE's code: `database/migrations/2026_12_23_090000_add_sms_and_email_switches_to_users_table.php`,
`app/Traits/SendsSmsNotification.php`, `app/Jobs/Send*NotificationToUsersJob.php`, the profile and Users forms, and
`docs/change-requests/2026-12-23-visits-maps-pages-and-notification-channels.md`.
