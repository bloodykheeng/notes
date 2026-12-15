# A wrong role downloads everything, then is stuck with no way out

> **For:** Letshego (`D:\coding\new wave\letshego\letshego-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Resolved in Letshego on 15/12/2026 (API fad49e2, app bc5c264 on `farouk`). Applied as written: the API refuses at the password, code and Google steps and at `check-app-status` (`App\Support\FieldAppAccess`, 403 `role_not_on_app`, `web_url`, logged `field_app_refused`); the app never starts the first download for such a role and shows `NotForThisAppScreen` (reason + Sign out, which still refuses while anything is unsent). Tests: `AuthTest` (4 new), `role_tab_shell_test`. Did not apply: a separate "Sign in as someone else" button (Sign out lands on sign-in, so one button does both).

## The problem

bloodykheeng, 14/12/2026: signing in on the phone app with an account whose role is not a field role (an Admin),
the app first downloads data, then says the app is not for this role, and **there is no way back**: no Sign out, no
"use another account". The only way out is to uninstall the app and install it again. Two faults:

1. **The role is checked after the first download, not before.** The phone downloads the portfolio for someone who
   may not use the app at all (wasted data bundles, and records on a phone that should not hold them).
2. **The refusal is a dead end.** A screen with only a sentence, while the person is still signed in, so reopening
   the app lands on the same screen.

## Proof (read 14/12/2026, nothing changed in Letshego)

- `letshego-flutter/lib/screens/auth/otp_screen.dart:83-85`: a verified code goes straight to
  `FirstDownloadGate(child: RoleTabShell())`, so the download runs for every role.
- `letshego-flutter/lib/screens/home/role_tab_shell.dart:225-259`: `_tabsForRole` knows only `Sales Agent` and
  `Relationship Officer`; any other role gets a `Scaffold` with the text "This app is only for Sales Agents and
  Relationship Officers." and nothing else (no button).
- `letshego-laravel/app/Http/Controllers/Api/V1/AuthController.php`: `issueToken` hands a token to any role from
  the app's sign-in (password, code or Google), so the download endpoints serve the data too.

## The fix

1. **Decide before anything downloads, on the server.** The app says it is the app (`client: mobile` or the
   `device_name`), and the sign-in answers, before issuing a token, with a clear refusal for roles the app does not
   serve: `403`, `code: "role_not_on_app"`, "This app is for Sales Agents and Relationship Officers. Sign in on the
   web at <address>." No token, so nothing can download. Keep the check in the app too (a role changed later).
2. **A refusal is never a dead end.** Wherever a signed-in person cannot go on (wrong role, account suspended,
   device removed, version too old), the screen says why in one sentence and offers **Sign out** and **Sign in as
   someone else** (and the web address when that is where they should go). Signing out clears the token and the
   downloaded data for that account, so the next person starts clean.
3. **A role changed while signed in** (an agent made Admin): the next sync or profile check answers `role_not_on_app`;
   the app shows the same screen with Sign out, and wipes the local copy after the person confirms (nothing unsent
   is lost: send the outbox first, or say what is waiting).

## Checks to run

- Sign in on the app as an Admin: nothing downloads (watch the server's access log), the message names the web, and
  Sign out works.
- Change a field agent's role on the web while their phone is signed in: the app shows the screen at its next sync,
  sends what was waiting first, and Sign out returns to sign-in with an empty local copy.

## Tests

- Feature test: the app's sign-in with an Admin account answers 403 `role_not_on_app` and creates no token.
- Widget test: the refusal screen has Sign out and Sign in as someone else, and Sign out reaches the sign-in screen.

## Where Kheengz does it

Kheengz's phone app (`kheengz-mobile`, plan `kheengz-workspace/docs/plan-mobile-app.md` §3) checks who may use the
app before the first download and puts Sign out on every screen that refuses someone. The general rule is in
`architecture/offline-first-sync-at-scale.md`, "The first sign-in on a new device".
