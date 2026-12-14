# Inline rate limits share one counter

> **For:** GiftNest (`D:\coding\new wave\giftnest\giftnest-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Open

## The problem

Laravel keys an inline limit with no name (`throttle:20,1`) on the signed-in account, or on the IP when signed out
(`ThrottleRequests::resolveRequestSignature()`), **not on the route**. Every unnamed inline limit therefore counts the
same requests. A tight limit inside a loose group is refused (429) as soon as the person has made more requests than
the tight limit in the minute, anywhere. Kheengz copied GiftNest's routes and found it on 11/12/2026: a vendor who had
loaded more than 10 things in a minute was refused the debt payment prompt (`throttle:10,1` inside the signed-in
`throttle:240,1` group), and storefront reads from one IP used up that IP's 20 sign-ins. The Pest suite never saw it
(few requests per test); the end-to-end journey did.

## Proof in GiftNest (read 14/12/2026, nothing changed there)

`giftnest-laravel/routes/api.php`:

- line 44: `Route::middleware('throttle:20,1')` (sign-in and password reset)
- line 53: `->middleware('throttle:3,1')` (resend an email code)
- line 99: `->middleware('throttle:120,1')`
- line 103: `Route::middleware(['auth:sanctum', 'throttle:240,1'])` (everything signed in)

Signed out, 44, 53 and 99 share one count per IP: three resend taps after anything else from that IP in the minute
are refused, and 20 public requests lock the IP out of signing in (an office or a mobile network's shared IP makes
that everyone's problem). Signed in, anything else inline-throttled inside the 240 group shares its count.

## Checks to run first

1. `grep -n "throttle:[0-9]*,[0-9]*'" giftnest-laravel/routes/*.php`: every hit with no third argument shares the
   counter. Named limiters (`RateLimiter::for('name', ...)` and `throttle:name`) are keyed by their own name and are
   fine.
2. In Tinker or a test: sign in, make 4 requests to any signed-in route, then call the resend route: today it answers
   429.

## The fix

Give every inline limit its own counter with the third argument, the prefix:

```php
Route::middleware('throttle:20,1,auth')->group(...);
Route::post('auth/email/resend', ...)->middleware('throttle:3,1,email-resend');
Route::middleware('throttle:120,1,webhooks')->group(...);
Route::middleware(['auth:sanctum', 'throttle:240,1,signed-in'])->group(...);
```

Or turn a limit into a named one (`RateLimiter::for`), which GiftNest already does for four.

## The test that proves it

Copy `kheengz-laravel/tests/Feature/RateLimitsTest.php` and adapt the routes:

1. Signed in, 15 requests elsewhere, then the tight route answers on its own terms (a validation error), not 429.
2. 25 public reads from one IP, then sign-in still answers (422 for a wrong password), not 429.
3. 21 sign-in attempts are still stopped (429): the limit still works.

Run it once without the prefixes to see 1 and 2 fail.

## Kheengz files to copy from

- `kheengz-laravel/routes/api.php` (the comment at the top of the `v1` group, and every `throttle:N,1,<name>`)
- `kheengz-laravel/tests/Feature/RateLimitsTest.php`
- `kheengz-laravel/docs/rate-limits.md` ("Every inline limit names its counter")
- Commit `4851f2f` in kheengz-laravel ("Each rate limit counts on its own")

The rule is also in `ai-agents/build-laravel-nextjs-app-with-an-ai-agent.md` ("Every inline rate limit names its
counter").
