# Inline rate limits share one counter

> **For:** Alpha (`D:\coding\new wave\CPA accounts system\alpha-fund-system-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Open

## The problem

Laravel keys an inline limit with no name (`throttle:10,1`) on the signed-in account, or on the IP when signed out,
**not on the route**, so every unnamed inline limit counts the same requests: a tight limit is refused (429) once the
person or the IP has made that many inline-throttled requests anywhere in the minute. Found in Kheengz on 11/12/2026
(a vendor who had browsed was refused a payment prompt). The full write-up, fix and test:
[giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md](../giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md).

## Proof in Alpha (read 14/12/2026, nothing changed there)

`alpha-fund-laravel/routes/api.php`, every one with no name:

- line 84: `throttle:10,1`; line 123: `throttle:10,1`
- line 90: `throttle:20,1` (onboarding); line 98: `throttle:60,1` with `onboarding.token`
- line 144: `throttle:60,1` with `optional_auth`; line 163: `throttle:120,1` (support, public)
- line 177: `throttle:60,1` (signed in), and line 184 `->withoutMiddleware('throttle:60,1')`

Signed out, all of these share one count per IP: someone who opened 10 public or onboarding pages in a minute is
refused by the 10-a-minute groups (sign-in, if that is what 84 or 123 guard), and people behind one office or mobile
IP share it with each other. Signed in, 144 (`optional_auth` signs them in) and 177 share one count per account.

## Checks to run first

1. Confirm what lines 84 and 123 guard, and whether anything at line 184 still runs under another unnamed limit.
2. A test: 11 public requests from one IP, then the line-84 route: today 429.

## The fix and the test

As in the GiftNest note: a name on every inline limit (`throttle:10,1,sign-in`, `throttle:20,1,onboarding`, ...),
or a named `RateLimiter::for`, and Kheengz's `tests/Feature/RateLimitsTest.php` adapted. `withoutMiddleware` must
then name the same string (`throttle:60,1,signed-in`).
