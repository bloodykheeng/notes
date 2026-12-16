# Inline rate limits share one counter

> **For:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Resolved in MRDRS on 16/12/2026 (mrdrsapi 6a8c01d): all 17 inline limits named (`throttle:N,M,<name>`); `tests/Feature/RateLimitsTest.php` checks no route has an unnamed limit and that 7 permission saves no longer block changing one's password (it gave 429 before the fix). 135 API tests pass.

## The problem

Laravel keys an inline limit with no name (`throttle:10,1`) on the signed-in account (or device), or on the IP when
signed out, **not on the route**, so every unnamed inline limit counts the same requests: a tight limit is refused
(429) once that caller has made that many inline-throttled requests anywhere in the minute. Found in Kheengz on
11/12/2026. The full write-up, fix and test:
[giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md](../giftnest/2026-12-14-from-kheengz-rate-limits-share-one-counter.md).

## Proof in MRDRS (read 14/12/2026, nothing changed there)

`mrdrsapi/routes/api.php`, 17 inline limits, none named, and no `RateLimiter::for` anywhere:

- devices: 510 enrol `10,1`; 511 sign-in `20,1`; 515 facility `30,1`; 516 check-password `10,1`; 518 push `30,1`;
  521 DHIS2 report `30,1`; 522 DHIS2 value `60,1`
- console: 534 login `10,1`; 535 group `6,1`; 544 change password `6,1`; 557 logo `20,1`; 559 staff password `20,1`;
  561 add staff `30,1`; 564 staff permissions `120,1`; 615 and 617 DHIS2 check and refresh `10,1`; 620 account test
  `20,1`

Most likely to bite: a device that read 10 DHIS2 values in a minute (522, up to 60 allowed) is refused
`check-password` (516), and report submission once past 30; a console user who set 6 staff permissions in a minute
(564, up to 120) cannot change their own password (544) or use the 535 group. Signed out, console login (534) and
device enrolment and sign-in (510, 511) share one count per IP, which a facility's devices behind one network share.

## Checks to run first

1. Which guard each block uses (devices and console users are different callers, so different keys).
2. A test: as one console user, 7 permission changes, then change password: today 429.

## The fix and the test

As in the GiftNest note: a name on every inline limit (`throttle:6,1,console-password`, `throttle:60,1,dhis2-value`,
...), or named `RateLimiter::for` limiters, and Kheengz's `tests/Feature/RateLimitsTest.php` adapted.
