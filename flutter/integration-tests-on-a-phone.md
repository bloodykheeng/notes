# Integration tests on a real phone: one walk-through per role, deterministic, hands-off

**For the AI agent.** Learned on the Letshego field app, 16 Dec 2026: four stale integration tests cost hours, one
broken assumption per run. Read this before writing, changing or running an `integration_test` on a phone.

## 1. How many tests: one walk-through per role

- **One test per role that walks that role's real day**, end to end: sign in, the first download, Home, the main job,
  the result where the person would look for it. Letshego: the sales agent (Home → capture a prospect with real GPS →
  make them a lead → find them under Leads → Me's theme toggle) and the relationship officer (Plan → a plan → a lead's
  record → check in beside them → check out → refused 1.4 km away).
- **No extra file per screen.** A "does the app start" test is already covered by every walk-through; a "Home and Me"
  test that signs in as the same person is a few checks inside that person's walk-through. Each extra file costs a
  full build and install (about two minutes on a phone) and repeats the same sign-in.
- Screens, states and logic are unit and widget tests (fast, many). Integration tests are few and walk real flows.

## 2. Deterministic wherever the tester is

- **Never depend on where the phone is.** Someone else runs it from another town; you move. Anything the device
  measures (location, time, camera) goes through the app's own abstraction (the package-wrapper rule: an interface in
  `services/abstractions/`, registered in `get_it`), so the test registers one it controls:
  `getIt.unregister<LocationService>(); getIt.registerSingleton<LocationService>(placed);` right after setup, before
  anything reads it. Then place the phone relative to the data: read the lead's saved point from the phone's own
  records, put the phone 4 m away (accepted) and 1.4 km away (refused with the distance). The web's Playwright spec
  does the same with the browser's geolocation.
- **Use the real sensor only where measuring it is the flow's point** (capturing a prospect where the phone is).
- **Make or find the data the test needs, never fixed ids.** Seeded ids change on every reseed: find the first plan
  and the first lead with a saved point on screen (keys by prefix, `plan_lead_record_tap_<id>`, read the id from the
  key), or create a throwaway record in the test. Clean up what you leave open (check out an open visit first).

## 3. Waiting: for conditions, never for "settled" or for a time

- **Never `pumpAndSettle` against the live app.** It waits until nothing animates, and a live app never stops (a
  sync's spinner, a skeleton during a download): Flutter documents this (flutter/flutter#100130). The test then sits
  for ever on a screen that looks right.
- **Every step waits for its own condition, with a reason**: `waitUntil(tester, () => find.byKey(...).evaluate()
  .isNotEmpty, timeout: ..., reason: 'the Add prospect form')`, so a failure says what never came. The code screen
  after Sign in, the form after a tap, the row in the list after Save, the form gone after Save.
- Fixed waits only for short animations (`settle(tester, 500 ms)`: a frame every 100 ms).
- **If something keeps animating, find its owner** before changing the test: count `SchedulerBinding.instance
  .transientCallbackCount` and list each spinner on screen with its ancestors. Letshego found a real bug this way: a
  list's foot showed a spinner whenever there were more rows, for ever (fixed: only while loading). Do not call
  `debugAssertNoTransientCallbacks` in a test: it reports an error and fails the test.

## 4. Hands-off: nobody at the phone

- **A test cannot tap Android's permission dialog.** Grant the runtime permissions from the host, again every two
  seconds for the whole run (`flutter test` reinstalls the build): `adb shell pm grant <package>
  android.permission.ACCESS_FINE_LOCATION` (and COARSE, POST_NOTIFICATIONS, CAMERA). Put it in a script with the
  `adb reverse` ports and the env file (Letshego: `tool/run_integration_test.sh <file> [device]`).
- `flutter test` on a device **removes its build when it ends**: the app "closing by itself" is that, not a crash.
- A debug test build cannot install over a release build signed with another key: the person's installed app has to
  go first (ask; they sign in again after). Put their build back when done.

## 5. Before running: check the test against today's app

- **Every key the test uses must exist in the app** (a loop: each `Key('...')` in the test, grep it in `lib/`).
  Expectations written for an older design (a button removed, then put back) fail for the wrong reason: check the
  git history to see which side is current (`git log -S "<key>"`), then update the test to the agreed design.
- **Messages change wording**: assert on the stable part ("km from", "saved place"), not a whole sentence.
- **Run one file at a time and read each result as it lands.** A batch that reports at the end hides the first
  failure while you wait; and say "it is running" only when you have looked.
