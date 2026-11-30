# Never broadcast a record on a public Reverb channel

Found in Letshego on 30 Nov 2026; **GiftNest has the same code** (Letshego copied it): check and fix it there.

## The problem

A Reverb / Pusher **app key is public by design**: it ships in the web bundle (`NEXT_PUBLIC_REVERB_APP_KEY`) and in
the mobile app. Anyone can open a socket with it and subscribe to any **public** channel (`new Channel('users')`).

Letshego had `App\Events\UserEvent` broadcasting `new UserResource($user)` on the public `users` channel on every
create, update and delete of an account: name, email, phone, staff ID, branch, territories. Anyone with the key could
listen and collect staff details. The web listened with `echo.channel('users')` (`hooks/useRealtimeResource.ts`).

## What to look for in GiftNest

- `grep -rn "new Channel(" app/Events` and every `broadcastWith()` returning a resource or model.
- `grep -rn "echo.channel(" ` in the Next app (public subscriptions).
- `routes/channels.php`: public channels need no entry, which is why nothing flagged it.

## The fix (as Letshego did)

1. Send a **signal, not the record**: `{resource, id}` only (Letshego's `App\Events\RecordsChanged`).
2. On **private channels**, one per person who should hear it: `new PrivateChannel("App.Models.User.{$id}")`, the
   audience worked out on the server (the person, their branch managers, head office).
3. The screen refetches through the normal API, with the reader's own permissions (`invalidateResource`).
4. Delete the old event and the public listener; a test asserting every channel starts with `private-` and the payload
   keys are only `resource` and `id` (Letshego: `tests/Feature/Api/LiveRecordsTest.php`).

Letshego commits: API 66b4ab4, web fa7bf41 (branch `farouk`).
