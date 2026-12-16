# Signing in with an account the app does not serve: download first, refusal after, no way out

> **For:** MRDRS (`D:\coding\new wave\mrdrs\mrdrs-workspace`)
> **From:** Kheengz (`D:\coding\bloodykheeng projects\fahim\kheengz-workspace`), written 14/12/2026
> **Status:** Did not apply (checked in MRDRS on 16/12/2026). MRDRS has no "role not allowed" refusal: every facility account with can_login signs in, and console (team) accounts live in another table, so they get "Wrong username or password" before anything downloads. What Farouk saw matches a finding of 16/12/2026: on his laptop, Windows search opened an OLD copy (1.0.9 in Program Files, or a 1.0.10 debug build) that cannot open the encrypted 1.0.11 database: it shows only the Dashboard with an error and "Sync problem", which looks like a refusal. The stale Start menu shortcut was removed; 1.0.11 to be installed over 1.0.9. Sign out stays on that screen. If it ever shows again with 1.0.11, reopen this note with the account used.

## The problem

bloodykheeng, 14/12/2026: "in MRDRS when I log in as admin on the app it downloads data, then after it tells me I
can't log in, not allowed role, and there is no way to go back and log in as another user; the only option is to
delete the app and install it again." Two faults, as in Letshego (same note there):

1. **The account is judged after the facility's records have downloaded**, not before.
2. **The refusal is a dead end**: no Sign out, no "sign in as someone else", so the app reopens on the same refusal.

## What the code shows (read 14/12/2026, nothing changed in MRDRS)

- `uhfmris-flutter/lib/screens/login_page.dart:307-356`: a new facility signs in on the server
  (`EnrolmentService.signIn`), the app restarts on the facility, `_firstDownloadAndSignIn` downloads **everything**
  (`_downloadAll()`), and only then `_submit()` signs the person in against the downloaded `users` table.
- `mrdrsapi/app/Http/Controllers/DeviceController.php:118`: the server's enrol checks the facility, `is_active`,
  `can_login` and the password, **not whether the account is one the app serves**, so a device is enrolled and the
  download allowed for any account.
- The refusal text was not found by searching the app and the API ("not allowed", "role", "can't log in"): it may be
  a console (MRDRS team) account, an account with no facility role, or a screen built from permissions. **Reproduce
  it first** with the account bloodykheeng used, then fix where it really comes from.

## The fix

1. **Refuse on the server before enrolling and before any download**: an account the app does not serve (a console
   or MRDRS-team account, `can_login` false, no role at this facility) gets a 422/403 with a sentence that says
   where to go instead ("MRDRS team accounts use the console at <address>"). No device token, nothing downloads.
2. **Every screen that stops a signed-in person** (this refusal, a device removed, a facility left, an app too old)
   offers **Sign out** and **Sign in as someone else**, plus **Switch facility** when the device has another one.
   Never a screen with only text.
3. If the refusal happens after a download (a role changed later), send what is unsent first, then let the person
   remove the facility from the device from that screen.

## Checks to run

- Sign in on a fresh device with the account that showed the refusal: nothing downloads (access log), the message
  says where to go, and Sign in as someone else works without reinstalling.
- The same on a device that already has another facility: Switch facility is offered.

## Tests

- API feature test: enrolling with an account the app does not serve answers the refusal and creates no device.
- Widget test: every refusal screen has a working Sign out.

## General rule

`architecture/offline-first-sync-at-scale.md`, "The first sign-in on a new device".
