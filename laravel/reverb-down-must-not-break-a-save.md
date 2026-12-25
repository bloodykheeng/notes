# Reverb down must never break a save

Found in SMS Portal on 25 Dec 2026, by running the browser tests with Reverb switched off. **Letshego and GiftNest have the
same code** (notes in `project-inbox/`). SDS and MRDRS are safe.

## What the person saw

Opening an account showed a red `Pusher error: cURL error 7: Failed to connect to 127.0.0.1:8080` on the form. The account
**had been made**: pressing again would only say that the email is taken. (Reverb speaks the Pusher protocol, so Laravel's
error says "Pusher" even though nothing here uses Pusher.)

## Why the try/catch did not help

```php
class RecordsChanged implements ShouldBroadcastNow, ShouldDispatchAfterCommit { ... }

try {
    broadcast(new self(...))->toOthers();
} catch (Throwable $e) {
    report($e);              // looks safe, and is, outside a transaction
}
```

Inside `DB::transaction(...)`, `ShouldDispatchAfterCommit` puts the event aside until the commit. The `try` ends with nothing
sent. The real send happens at the commit, outside the `try`, and its exception comes out of `DB::transaction()` as if the
save had failed: a 500, after the row is stored. Outside a transaction it is sent at once and the `try` works, which is why
it looks fine when tried by hand.

## The fix

One interface, Laravel's own (`Illuminate\Contracts\Broadcasting\ShouldRescue`). The framework then catches and reports the
failure where the send really happens, so the `try` can go:

```php
class RecordsChanged implements ShouldBroadcastNow, ShouldDispatchAfterCommit, ShouldRescue
```

Put it on every event that only refreshes screens. `rescue(fn () => broadcast(...))` around the call is enough only when the
event does **not** wait for the commit (SDS's chat).

## The rule behind it

- Live updates are a nicety: a missed one makes a screen late, never wrong. They may never decide whether a save worked. The
  same goes for a push notice, an email or an audit entry sent beside the save.
- **A `try` around something that is put off catches nothing.** Ask where the work really runs: at the commit, in the queue,
  after the response.
- Screens must not count on Reverb alone: refetch on focus, and poll while something is in progress.

## The test

`phpunit.xml` has `BROADCAST_CONNECTION=null`, so the normal tests can never see this. Point one at a port nobody answers on:

```php
config(['broadcasting.default' => 'reverb', 'broadcasting.connections.reverb' => ['driver' => 'reverb', 'key' => 'k',
    'secret' => 's', 'app_id' => '1', 'options' => ['host' => '127.0.0.1', 'port' => 1, 'scheme' => 'http', 'useTLS' => false]]]);
$this->postJson('/api/v1/auth/register', [...])->assertCreated();
```

It needs somebody to be told (an admin in the database), and an action that saves inside a transaction. Without
`ShouldRescue` it answers 500. Now and then, run the browser suite with Reverb off too.

SMS Portal: `app/Events/RecordsChanged.php`, `tests/Feature/Api/RegisterAndDashboardTest.php`.
