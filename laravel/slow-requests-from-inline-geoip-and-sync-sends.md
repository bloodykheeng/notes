# A 16-second login: geo-IP on the request thread, and everything else sent synchronously

Logging in took about 16 seconds before the OTP form appeared. Nothing failed, nothing
was logged, no error anywhere. Found December 2026 on a Laravel 11 API; the pattern is
general.

---

## The cause

An audit-logging trait decorated every entry with the caller's city and country:

```php
// app/Traits/Loggable.php -- the slow version
$position = Location::get($request->ip());
activity($logName)->withProperties([...])->log($message);
```

`stevebauman/location` defaults to the `IpApi` driver — an HTTP call to
`http://ip-api.com` — and when it returns nothing it tries **four fallback drivers in
sequence**.

Every address an internal application logs is private: `172.16.x.x`, `10.x.x.x`.
`ip-api.com` cannot resolve a private address and never will. So each call made an
outbound request, waited out the timeout, tried four more, and returned `null`.

Measured on the box:

```
172.16.190.3     no result     4.46 s
10.212.134.9     no result     3.30 s
```

Per logged action. On the request thread. For a result that was always empty. A login
writes several audit entries.

**The tell:** a delay that is a multiple of a few seconds, scales with the number of
logged actions rather than the amount of data, and produces no errors. That shape is
almost always a synchronous network call for something nobody is waiting on.

---

## Fix 1 — guard the lookup at the driver, not the call site

There were 23 inline `Location::get()` calls across the controllers. Editing 23 places
means 23 chances for the next person to add a 24th. Swap the driver instead:

```php
// app/Services/GuardedIpApiDriver.php
class GuardedIpApiDriver extends IpApi
{
    public function get(Request $request): ?Position
    {
        $ip = $request->getClientIp();

        // No public geo-IP service can resolve a private or reserved address.
        // Returning early is not an optimisation; it is the correct answer.
        if (! filter_var($ip, FILTER_VALIDATE_IP,
                FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) {
            return null;
        }

        $key    = 'geoip:' . $ip;
        $cached = Cache::get($key);
        if ($cached instanceof Position) return $cached;
        if ($cached === 'unresolved')    return null;

        try { $position = parent::get($request) ?: null; }
        catch (\Throwable $e) { $position = null; }

        // A miss is cached too, briefly, so a transient outage is not retried
        // on every single request.
        Cache::put($key, $position ?: 'unresolved',
            $position ? now()->addDay() : now()->addMinutes(10));

        return $position instanceof Position ? $position : null;
    }
}
```

```php
// config/location.php
'driver'    => App\Services\GuardedIpApiDriver::class,
'fallbacks' => [],   // four drivers in sequence is four timeouts, not resilience
```

Every call site is fixed without being touched.

---

## Fix 2 — queue the audit write, and pin the event time in the caller

```php
public function logActivity(string $logName, string $message, array $properties = []): void
{
    $causer  = Auth::user();
    $request = request();

    LogActivityJob::dispatch(
        logName:   $logName,
        // ...
        ip:        $request?->ip(),
        userAgent: $request?->header('User-Agent'),
        // Pinned here, not in the job. The queue may run it seconds or
        // minutes later, and "when it happened" is not "when we got round
        // to writing it down".
        occurredAt: now(),
    );
}
```

```php
// in the job
activity($this->logName)
    ->withProperties(array_merge($context, $this->properties))
    ->createdAt($this->occurredAt);     // not now()
```

Also write `occurred_at` into the properties array, so the event time survives
anything that later rewrites `created_at`.

**This is the part people get wrong.** Moving logging to a queue without pinning the
timestamp quietly corrupts your audit trail: every row records when the worker was
free, and under load the ordering stops matching reality. An audit log that lies about
time is worse than no audit log, because it will be believed.

Capture in the caller, not the job: `ip()`, the user agent, the authenticated user,
and the time. None of them exist in a worker process.

---

## Fix 3 — every outbound call needs a timeout

```php
// before -- inherits Laravel's 30-second default
$response = Http::get(config('services.sms.url'), $params);

// after
$response = Http::connectTimeout(5)->timeout(10)->get(config('services.sms.url'), $params);
```

A gateway whose response you never read should not be able to hold a request open for
thirty seconds.

---

## Fix 4 — queue mail and SMS, and encrypt the payloads that deserve it

```php
Mail::to($user->email)->queue(new SendAccountActivationCode($code));   // not ->send()
SendSmsNotificationToUsersJob::dispatch([$user->id], 'Login OTP', $message);
```

Jobs whose payloads carry OTP codes or plaintext passwords:

```php
class SendEmailNotificationToUsersJob implements ShouldQueue, ShouldBeEncrypted
```

Queued payloads sit in a database table in cleartext otherwise, readable by anything
with a connection, and they outlive the request by as long as the queue is backed up.
`ShouldBeEncrypted` on the mailable also propagates through `Mail::queue()`.

**Leave the mail-test endpoint synchronous**, and say why in a comment. Its only
purpose is to report whether the transport works; queueing it moves the answer out of
the response and defeats the diagnostic.

---

## Two consequences to plan for

**Logins now depend on the queue workers.** If the OTP email is queued and every
worker is stopped or running stale code, nobody can log in. Restarting workers after a
deploy stops being hygiene and becomes part of the deploy:

```bash
sudo supervisorctl restart <app>-worker:*
```

**Audit rows now appear out of order relative to their IDs.** The `created_at` is the
event time; the insert order is the worker's. Sort by `created_at`, not `id`.

---

## Finding this in your own app

```bash
# outbound calls on the request thread
grep -rn "Location::get\|Http::get\|Http::post" app/ --include="*.php" | grep -v Jobs/

# synchronous mail -- ->send() rather than ->queue()
grep -rn "Mail::send\|Mail::to(.*)->send(" app/ --include="*.php"
```

Then measure, rather than guess:

```bash
php -r 'require "vendor/autoload.php";
$a = require "bootstrap/app.php";
$a->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();
foreach (["10.0.0.1","8.8.8.8"] as $ip) {
    $t = microtime(true);
    try { Stevebauman\Location\Facades\Location::get($ip); } catch (\Throwable $e) {}
    printf("%-16s %6.2f s\n", $ip, microtime(true) - $t);
}'
```

Four seconds against a private address is the whole bug, visible in one command.

> `php artisan tinker` will not run as the web user on a hardened box — psysh needs a
> writable `HOME` and `/var/www` is not. It dies before executing anything. Bootstrap
> the framework directly, as above.

---

## Gotchas

| Symptom | Cause |
| --- | --- |
| Slow request, no errors, no slow queries | synchronous outbound call nobody is waiting on |
| Delay scales with logged actions, not data | per-action network call — audit trail, geo-IP, notifications |
| Geo lookup slow *and* empty | private address against a public service; it will never resolve |
| Still slow after queueing one send | the package retried four fallback drivers; set `fallbacks => []` |
| Audit timestamps drift under load | the job used `now()` instead of a time pinned by the caller |
| `ip()` is null in a job | there is no request in a worker; capture it in the caller |
| Nobody can log in after a deploy | queued OTP mail, and the workers are stopped or stale |

## Second case: Letshego, 16 Dec 2026

Sign-in on the field app "took long to bring the code". The API sent the code with `Mail::send` inside the sign-in
request (a convention had said "OTP mail sent synchronously: someone is waiting"), and the password-reset code and
its confirmation the same way; the audit trail's geo-IP lookup was already inside a queued job. Fixed as CFP: all
three go through one queued job that implements `ShouldBeEncrypted` (the code never rests in plain text in `jobs`
or `failed_jobs`), failures logged by the job. Tests that asserted "no account email was queued" to prove another
email was not sent then failed, because the code now uses the same job: assert on the job's view, not the class.
**Check every app built from the same base for the same synchronous send.** A queued code makes sign-in depend on
a running worker: supervise it.
