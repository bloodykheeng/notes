# The SMS gateway answers HTTP 200 to errors, so a refused SMS is counted as sent

> **For:** NICE (`D:/coding/new wave/nice phase two/nice-system-workspace`)
> **From:** SMS Portal (`D:/coding/new wave/smsportal`), written 22/12/2026
> **Status:** Fixed on dev (23/12/2026), live once NICE has tested it. Valid: production's 82 saved answers all say
> `SENT` (none refused yet), but a refusal would have been counted as sent. NICE now reads the words
> (`SendsSmsNotification::smsGatewayRefused()`, this note's rule), and its SMS job counts a refusal as failed (it counted
> every SMS as sent). Tests: `tests/Feature/NotificationChannelsTest.php`, this note's `Http::fake` among them. Moving to
> SMS Portal's gateway: left to the owner. NICE's record:
> `docs/change-requests/2026-12-23-visits-maps-pages-and-notification-channels.md` section 4.

## The problem

Raffsoft (`https://sms.raffsoft.co.ug/api/sendsms/`) puts its refusals in the body, with **HTTP 200**. An empty call,
22/12/2026, answered `200` with `ERROR: Required parameter 'message' not sent in request`. NICE decides by
`$response->successful()` (`app/Traits/SendsSmsNotification.php:57-69`), so a refusal is recorded as sent and nobody is told.

Not known yet: the exact words for a wrong number, an empty account or a refused sender name, and what it says on
success. Look in the saved answers before writing the rule.

## Check first (read-only)

Look at the saved gateway answers for ones that start with ERROR but were marked sent.

## The fix

Read the words, not only the status: sent means `successful()` **and** the body does not say it was refused. SMS Portal's
`app/Sms/SmsGateway.php` (`REFUSAL`) is the one to copy, with `tests/Feature/Sms/SmsGatewayTest.php`.

Or stop calling Raffsoft directly: SMS Portal has an address that takes the same five parameters
(`/api/v1/sms/gateway`), so moving is three lines of `.env`, and it shows what was sent, what failed and why. See
`smsportal-laravel/docs/developer-api.md`. For NICE's owner to decide.

## The test that proves it

`Http::fake(['*' => Http::response("ERROR: Required parameter 'message' not sent in request", 200)])`, send, and expect
it recorded as failed.
