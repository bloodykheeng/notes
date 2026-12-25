# With Reverb down, a save made in a transaction answers 500 after it is stored

> **For:** Letshego (`D:/coding/new wave/letshego`)
> **From:** SMS Portal (`D:/coding/new wave/smsportal`), written 25/12/2026
> **Status:** Open

## The problem

`App\Events\RecordsChanged` waits for the commit (`ShouldDispatchAfterCommit`), but the `try` that should survive Reverb being
down is around `broadcast()`. Inside a `DB::transaction` the send happens at the commit, after the `try` is over: the
exception comes out as a 500 although the record was stored. SMS Portal had the same code, and its sign-up showed
`Pusher error: cURL error 7` to a new customer whose account had been made. The whole story:
[../../laravel/reverb-down-must-not-break-a-save.md](../../laravel/reverb-down-must-not-break-a-save.md).

## Proof (read-only, 25/12/2026)

`letshego-workspace/letshego-laravel/app/Events/RecordsChanged.php`: the class line has `ShouldBroadcastNow, ShouldDispatchAfterCommit` and no
`ShouldRescue`; the `try` is at lines 59-65. Not run there: check it with the test below first.

## The fix

Add `Illuminate\Contracts\Broadcasting\ShouldRescue` to the class and take the `try` out. The installed Laravel has it. Look at
the other events that implement `ShouldBroadcastNow` too.

## The test that proves it

Broadcasting pointed at a port nobody answers on, then a save that runs in a transaction: it must succeed. Copy
`it('works with the live updates down...')` from SMS Portal's `tests/Feature/Api/RegisterAndDashboardTest.php`, and see it fail
without the interface.

## Also

`app/Http/Middleware/TouchLastSeen.php:24` updates through Eloquent, so every use of the dashboard moves the account's
`updated_at` ("Last updated"). `->toBase()->update(...)` leaves it alone; check the sign-in stamp (`lastlogin`) the same way.

The web menu does not bring the lit row into view when a page is opened from a card or a link:
[../../nextjs/dashboard-sidebar-groups.md](../../nextjs/dashboard-sidebar-groups.md), rule 12.
