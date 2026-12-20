# Notifications in a Flutter app on Windows and Android: Android push, Windows tray (2026)

How a clinic records app (Flutter on Windows PCs and Android phones, Laravel API, Reverb for live sync) alerts people:
a lab result, a bill, a message from the facility. Built and checked Nov 2026. Live sync itself:
[realtime-reverb-from-flutter.md](realtime-reverb-from-flutter.md).

## Why the two platforms differ

| | Android | Windows (a Flutter .exe) |
| --- | --- | --- |
| Push when the app is closed | Firebase Cloud Messaging (`firebase_messaging` 17.x: Android, iOS, macOS, web) | No Firebase client. Microsoft's WNS needs the app as an MSIX package, a multi-tenant Entra app registration, a mapping request mailed to Microsoft (weekly turnaround), a fresh channel URI each launch. `windows_push` 0.1 wraps it (new, unproven). |
| What we did | FCM push, targeted per person | Keep the app running in the tray (it starts with Windows), live sync through Reverb, Windows notifications from the app |
| Next.js comparison | n/a | A web app gets push on Windows because the browser (Chrome, Edge) runs a service worker and talks to the browser's push service. A Flutter exe has no browser. |

## Android push (Firebase)

**Server (Laravel):**

- The device sends `PUT devices/me/push {token, user_id, audience[]}` at start, after sign-in and sign-out, every few
  minutes, and when Firebase renews the token (the client sends only when something changed). `audience` = the role
  names the signed-in person receives, computed by the app with the same function its bell uses, so push and bell
  agree. Columns on `devices`: `push_token` (hidden from every JSON), `push_user_id`, `push_audience` (json),
  `push_token_at`.
- A new notification row (`created` model event, after commit) queues a job: the facility's devices with a token, not
  revoked, not the sender's device, filtered by audience (facility: all; role: the name in `push_audience`; user: that
  `push_user_id`).
- Send with **FCM HTTP v1**: `POST https://fcm.googleapis.com/v1/projects/{project}/messages:send`, a Google access
  token from the service account (`google/auth` `ServiceAccountCredentials`, scope `firebase.messaging`, cached 50
  minutes). The legacy server key API is gone. `UNREGISTERED` / 404: forget the token.
- The key file path comes from `config('services.firebase.credentials')` (env `FIREBASE_CREDENTIALS`), never `env()`
  in code: with cached config `env()` returns null and push silently stops.
- Test with `Http::fake`; pre-fill the cached access token so the test signs nothing (generating an RSA key in a test
  failed on Windows PHP without an OpenSSL config).

**App:**

- Firebase settings from the build, like a `.env`, not from the source or a committed `google-services.json`:
  `flutter build apk --dart-define-from-file=<outside the repo>/test/app-build.json`, a small JSON generated from that
  project's `google-services.json` (api key, app id, sender id, project id). Read with
  `String.fromEnvironment(...)`; `Firebase.initializeApp(options: FirebaseOptions(...))`. A build without them has push
  off, nothing else changes. One file per server (test and production use different Firebase projects).
- `requestPermission()` (Android 13+ asks once); `getToken()`; `onTokenRefresh`.
- **Status bar and shade:** a notification channel created natively in `MainActivity.onCreate`
  (`NotificationChannel("mrdrs_alerts", ..., IMPORTANCE_HIGH)`, heads-up with sound); the server sends
  `android.notification.channel_id`. A **white vector icon** (`res/drawable/ic_stat_*.xml`, shape only) set as
  `com.google.firebase.messaging.default_notification_icon`, with a colour: the full-colour launcher icon shows as a
  white square. Manifest: `POST_NOTIFICATIONS`.
- App open: Android does not show notification messages itself; `onMessage` triggers a sync and the in-app bell shows
  it. App in the background or closed: the system shows it; a tap opens the app (`onMessageOpenedApp`).

## Windows: the tray, Laragon style

Packages: `tray_manager` **0.5.x** (0.7 moved to a brand-new native layer, `nativeapi`, written over FFI; pick the
proven line for field PCs), `window_manager` (already used for the custom title bar), `launch_at_startup`,
`local_notifier` (or `flutter_local_notifications` 23.x, which now supports Windows toasts).

- A tray icon (`.ico` from assets) with a tooltip showing the sync state ("MRDRS: synced", "offline, work is kept").
- Left click: open the window. Right click: a menu: **Open MRDRS, Sync now, [x] Start with Windows, [x] Close button
  keeps MRDRS in the tray, [ ] Minimise to the tray, Exit MRDRS.** Choices are saved (shared preferences).
- `windowManager.setPreventClose(true)` and a `WindowListener`: `onWindowClose` hides to the tray (or exits when that
  option is off); `onWindowMinimize` hides when "Minimise to the tray" is on. Hide = `hide()` +
  `setSkipTaskbar(true)`; show = `show()`, `setSkipTaskbar(false)`, `focus()`. Exit = `setPreventClose(false)`, destroy
  the tray, `destroy()` the window.
- The first time it hides, a Windows notification says it is still running and where (people think closing quits).
- Start with Windows on by default (a facility PC comes back connected after a power cut), started with `--hidden`, so
  it opens in the tray: `main(List<String> args)` passes the args; skip `show()` at start when hidden.
- No tray available (a locked-down PC): catch, turn prevent-close off, behave as a normal window.
- **One copy at a time, decided in the Windows runner, not in Dart.** An app hidden in the tray is invisible, so
  people open it again from the Start menu; a second copy would open the same database and run a second sync loop.
  - **Do not use the `windows_single_instance` plugin** (tried on MRDRS, removed 28 Nov 2026). Its pipe reader is a
    Dart isolate in an endless native (FFI) loop; Dart cannot stop an isolate inside native code, so **every exit of
    the app hung**: the process stayed in Task Manager "not responding", holding its files and its lock, and even
    `taskkill /F` reported "no running instance" while it stayed listed. The second copy exits from Dart after the
    engine started and hung the same way. It looked fine in a quick test (the second copy "went away" from the
    taskbar) and was caught only by counting processes.
  - **Do this instead** (the standard Win32 pattern): at the top of `wWinMain` in `windows/runner/main.cpp`, before
    Flutter starts, `EnumWindows` for a window of class `FLUTTER_RUNNER_WIN32_WINDOW` with the app's title that answers
    `SendMessageTimeout(WM_NULL, SMTO_ABORTIFHUNG, 1000 ms)`. If found: `AllowSetForegroundWindow`,
    `PostMessage(RegisterWindowMessage("APP_SHOW_WINDOW"))` (skip for a `--hidden` Start-with-Windows launch) and
    `return` (Flutter never ran in this copy). If only a stuck copy exists, start normally, so the app can always
    open. In `FlutterWindow::MessageHandler`, turn that registered message into a `MethodChannel` call ("show"), and in
    Dart call the tray's show (which also restores the taskbar button the tray hid).
  - Test it by counting processes (`Get-CimInstance Win32_Process -Filter "Name='app.exe'"`), not by looking at the
    taskbar: open, open again, open with `--hidden`, close with the X, open again; always one process, responding.
- **Any isolate in an endless FFI loop blocks the app's exit**, whatever the plugin. Prefer native code in the runner
  or OS callbacks over Dart polling loops in FFI.
- **After `flutter build apk`, the next `flutter build windows` can fail** with `C1083: Cannot open source file
  ...\windows\flutter\ephemeral\cpp_client_wrapper\*.cc`: the wrapper sources are gone but the build stamps say they
  were unpacked. Fix: `rm -rf windows/flutter/ephemeral .dart_tool/flutter_build` before each Windows build.
- **A stuck process locks the exe and DLLs** (`LNK1104`, `MSB3073` in INSTALL): rename them aside (Windows allows
  renaming files in use), then build; a sign-out or restart clears the stuck process.
- Checked on a laptop: the menu, the tooltip with the sync state, the X hiding the window with the process still
  running, Start with Windows registered as `uhfmris.exe --hidden` under `HKCU...CurrentVersionRun`.
- **Rebuilding while it sits in the tray fails** (`MSB3073 ... INSTALL.vcxproj`, exit code 1): the X no longer stops
  the app, so the old exe in `build\windows\x64\runner\Release` is locked. Quit it from the tray menu (or
  `Stop-Process -Name <exe>`) before `flutter build windows`.
- **The installer must end the app itself.** Inno Setup's `CloseApplications=yes` asks running apps to close (Windows
  Restart Manager), and a tray app treats that like the X: it hides and keeps running, so the update stops at "Setup
  was unable to automatically close all applications" until the person quits from the tray (MRDRS, 17 Dec 2026, on
  every Windows update). Fix in the `.iss`: a `PrepareToInstall` that runs `taskkill /F /T /IM <exe>` and waits a
  moment, before any file is copied. Test it the real way: start the app, close its window (tray), run the installer,
  check the exe's timestamp changed. Safe when every save is a database transaction; say so in the comment.

## Situations to walk on real devices

| Situation | Android | Windows |
| --- | --- | --- |
| App closed | Push shows in the shade | Closed to the tray: still connected, notifications show; exited: nothing until reopened (sync catches up) |
| Phone locked or asleep | High-priority push wakes the shade | n/a |
| Signed out | Only facility-wide notifications (no person, no roles) | Same, the bell is per person |
| Another person signs in | The server is told at once; their roles from then on | Same |
| Notifications refused (Android 13+) | Nothing in the shade; the bell still works | n/a |
| No Google Play services | Push off, the app works | n/a |
| Device revoked | Its token stops getting pushes (revoked devices are skipped) | Live sync refused |

## Checklist

- [ ] FCM HTTP v1 with a service account from config (not `env()` in code); stale tokens forgotten; tests with
      `Http::fake`.
- [ ] Targeting matches the app's own bell rule; never the sender's device; never a revoked one.
- [ ] Firebase settings from `--dart-define-from-file` outside the repo, one per server.
- [ ] Channel created natively, white status-bar icon, `POST_NOTIFICATIONS`.
- [ ] Windows: tray menu with the options, close and minimise behaviour, start with Windows hidden, a first-time
      notice, a fallback when there is no tray.
- [ ] One copy at a time: a second launch brings the running one forward.
- [ ] The installer ends the running app (`PrepareToInstall` + `taskkill`); tested with the app hidden in the tray.

## Two traps found after a Windows Update restart (Dec 2026)

- **Close-to-tray blocks a Windows restart.** On a restart or shut-down Windows (and Windows Update's Restart
  Manager) asks every window to close. An app that turns close into "hide to the tray" (`setPreventClose(true)`) never
  closes, so Windows lists it under "This app is preventing restart". Handle `WM_QUERYENDSESSION` / `WM_ENDSESSION` in
  `windows/runner` (or the close handler) and really quit when the session is ending; close-to-tray is only for the X.
- **Running a build straight from `build\windows\...\Release` registers THAT exe in Windows' startup list** (the
  start-with-Windows plugin writes `Platform.resolvedExecutable`). Rebuild the folder for another environment and the
  next login starts the wrong app (a production build that was never signed in: it looked like a lost session). After
  a test run from the build folder, point `HKCU\...\Run` back to the installed exe, in the plugin's exact format
  (`<path> --hidden`, no quotes), or the app's own switch reads it as off.
