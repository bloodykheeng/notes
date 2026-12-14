# Inline rate limits share one counter

> **For:** SDS (`D:\coding\new wave\mops sds\sds new\sds-mops-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Open

## The problem

Laravel keys an inline limit with no name (`throttle:20,1`) on the signed-in account, or on the IP when signed out,
**not on the route**, so every unnamed inline limit counts the same requests: a tight limit is refused (429) once the
person or the IP has made that many inline-throttled requests anywhere in the minute. Found in Kheengz on 11/12/2026.
The full write-up, fix and test:
[giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md](../giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md).

## Proof in SDS (read 14/12/2026, nothing changed there)

- `sdstool-laravel/routes/api.php` line 60: `throttle:20,1`; lines 73 and 86: `throttle:120,1` with `optional_auth`
  (the second is the visitor chat); line 100: `throttle:180,1` with `auth:sanctum`
- `sdstool-laravel/routes/web.php` line 22: `throttle:10,1` with `guest`

Signed out, 60, 73, 86 and the web route share one count per IP: a visitor chatting (each message and poll counts)
uses up the IP's 20 for whatever line 60 guards, and field staff behind one mobile network IP share it. Signed in,
73, 86 and 100 share one count per account.

## Checks to run first

1. Confirm what line 60 and the web route guard (sign-in?).
2. A test: 21 visitor-chat requests from one IP, then the line-60 route: today 429.

## The fix and the test

As in the GiftNest note: a name on every inline limit (`throttle:20,1,auth`, `throttle:120,1,visitor-chat`, ...), or
a named `RateLimiter::for`, and Kheengz's `tests/Feature/RateLimitsTest.php` adapted.
