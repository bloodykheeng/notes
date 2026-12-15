# Testing an Expo app on my Android phone over USB, by the agent itself

**For the AI agent.** My Android phone is often plugged into the PC by USB with USB debugging on. You can then test the
app yourself: open it in Expo Go, take screenshots, tap, type, and switch the Wi-Fi off and on to test offline. Do it
before telling me a screen works (14 Dec 2026, Kheengz: "bro, you have access to my phone, you can test it out
yourself"). It found two bugs in ten minutes that type checks and lint never would (below).

## The tools

- **adb** ships with scrcpy on this PC: `C:\scrcpy-win64-v3.3.1\adb.exe` (not on PATH). `adb devices -l` lists the
  phone (a Samsung, model `SM_G973F`). `scrcpy` in the same folder mirrors the screen if I want to watch.
- **Screenshot**, scaled down so it is cheap to read: `adb shell screencap -p /sdcard/s.png`, `adb pull`, delete it
  from the phone, resize to 540 wide (PowerShell `System.Drawing`). The phone is 1080 x 2280: a point on a 540-wide
  picture is twice that on the phone.
- **Tap / type / keys:** `adb shell input tap X Y` (phone pixels), `adb shell input text "..."`, `adb shell input
  keyevent 4` (Back).
- **Open the app in Expo Go:** `adb shell am start -a android.intent.action.VIEW -d "exp://<PC address>:8081"
  host.exp.exponent`; to reload from scratch, `adb shell am force-stop host.exp.exponent` first.
- **Offline:** `adb shell svc wifi disable` / `enable`. USB keeps adb connected; mobile data may stay on, but the
  local API is then unreachable, which the app must treat as offline. That is the real test of an offline-first app.
- **Is the phone awake?** `adb shell dumpsys power | findstr mWakefulness`. If it is locked with a PIN, ask me to
  unlock it: never type my PIN.

## Before you start

- **The PC's address changes** when the router hands out a new one (192.168.1.5, then .22, then .3 in one day). Check
  it (`Get-NetIPAddress -AddressFamily IPv4`), and test from the phone: `adb shell "toybox nc -z -w 3 <PC> 8081 && echo
  open"` (Metro) and port 8000 (the API). Then put that address in the app's `.env` and restart Expo.
- **Expo Go's "Failed to download remote update"** means the phone cannot reach Metro: almost always the address.
- **Have data to look at.** An empty list proves nothing. Place test records through the real API, as a user would
  (Kheengz: a buyer token from the code, then `POST public/orders` with a ULID `checkout_id`), with SMS on the `log`
  driver so nobody is texted. Check the server side with `php artisan tinker`.
- **Memory:** one heavy job at a time (`ai-agents/dev-pc-memory-and-servers.md`); the website's dev server off.

## A walk that proves offline first (Kheengz, 14 Dec 2026)

1. Open the app: the first download, Home, the list with its counts.
2. Open a record, Wi-Fi off: the sync line says offline; take a step (Confirm), then another (Packed): both saved,
   "2 waiting to send"; the server still has the old state (tinker).
3. Wi-Fi on: the phone sends both by itself; the server has the new state with the phone's times (`moved_at`) and the
   device; the line says "All sent".
4. A refusal: Wi-Fi off, take a step; meanwhile change the record on the server (the buyer cancels); Wi-Fi on: the
   phone shows Kheengz's reason and the record as the server has it; "Understood" clears it.

## What it caught that checks did not

- **A response shape read wrongly:** the app took `GET auth/profile`'s whole answer (`{ message, user, permissions }`)
  as the person, so Home crashed on `user.name`. Read the controller for the real shape; never guess one.
- **A refusal in a developer's words:** "A Cancelled order cannot become Confirmed." became "The buyer marked it
  Cancelled (Bought elsewhere) before this reached Kheengz, so it cannot become Confirmed."
- **A photo upload that never left the phone** (Kheengz, same night): the stock change sent, the photo stayed
  "Waiting to send" and the app said "Offline" with Wi-Fi on. React Native's `FormData` file (`{ uri, name, type }`)
  failed in 50 ms because Expo Go's app folder has `%2540anonymous%252F` in its path. Fix: `fetch` from `expo/fetch`,
  appending the expo-file-system `File` itself (`form.append("photos[]", file, file.name)`); it reads the bytes
  through the file module. Lesson two: the sync engine took any non-network error for "offline" and retried forever;
  a failure on the phone itself is now kept on the item with its reason.
- **Sign-out lost work not sent:** a 401 wiped the phone's copy, outbox included, so the waiting photo vanished. Only a
  sign-out the person chooses (after a warning) wipes; a refused token keeps the copy, and the next sign-in wipes it
  only if it is someone else.

## Traps while testing

- **Saving `api.ts` or the session file signs the phone out** (dev only): Fast Refresh reloads the module holding the
  token. Expect to sign in again after editing them, or edit them before signing in.
- **The gallery is my real one.** Never upload my own photos as test data: make a plain test picture (PowerShell
  `System.Drawing`), `adb push` it to `/sdcard/Pictures/`, `am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE
  -d file:///sdcard/Pictures/<name>`, pick it, and `adb shell rm` it afterwards.
- **Type into the right box.** Taps move when the keyboard opens (the form slides up): screenshot after focusing a box,
  then type. A password typed into the email box shows on screen.
- **Buttons move as content grows** ("Add photo" shifts right with each photo): screenshot before each tap rather than
  replaying old coordinates.
- **Read positions off a 540-wide screenshot** (scale 2), not a 270-wide one: at scale 4 a misread of a few pixels
  missed "Add an option" and looked like a bug in the form for twenty minutes (Kheengz, 15 Dec 2026). When a tap seems
  to do nothing, put a `console.warn` in the handler and read `adb logcat -d -s ReactNativeJS:V` before suspecting code.
- **Back (keyevent 4) closes the screen when the keyboard is already down**, and typed work goes with it: close the
  keyboard with its own Done key or a tap on empty space. Typing (`input text`) with no box focused reaches Expo's
  dev shortcuts and can switch on the element inspector: turn it off from the dev menu (`input keyevent 82`).
- **A swipe can land on the keyboard** and type a digit into the focused box: close the keyboard before scrolling.
- **After editing a module that is not a screen** (the sync engine), Fast Refresh can leave the old code running: a
  test then "fails" on code already fixed. Reload from the dev menu (keyevent 82, Reload) before trusting the result.
- **A double tap** needs both taps in one shell: `adb shell "input tap X Y & sleep 0.08; input tap X Y"`; two adb calls
  are too slow. Pinch cannot be sent with `input`: ask me to try it.
- **The phone sleeps** during long waits (the screenshot is black, the bundle stalls at "downloading"): `adb shell
  input keyevent 224` wakes it; if Expo Go is stuck, force-stop it and open the `exp://` link again.
- **Memory:** Expo Go's Metro grows to about 600 MB over a session. Stop the servers once phone testing is done and
  before PHPStan or a test suite.

## No phone plugged in: the Android emulator, without Android Studio (Kheengz, 15 Dec 2026)

The emulator Android Studio installed runs on its own from the command line, with no window, and adb drives it
exactly like the phone (screenshots, taps, `uiautomator dump`). Opening Android Studio is not needed. Google's lighter
"ATD" test images exist too (about 1 GB to download); gaming emulators such as LDPlayer are not for development.

- **Start it lean**, or it takes 3.4 GB and freezes a 16 GB PC: `emulator -avd <name> -no-window -no-audio
  -no-boot-anim -no-snapshot -gpu swiftshader_indirect -memory 1536 -skin 720x1600 -cores 2` (about 2.9 GB). Wait
  for `adb shell getprop sys.boot_completed` to say 1 (about 60 s). It still looks like plain Pixel Android, not the
  owner's Samsung: check the look on the real phone.
- **Expo Go must match the SDK.** An old Expo Go says "Project is incompatible with this version of Expo Go". The
  right one is listed at `https://api.expo.dev/v2/versions/latest` (`sdkVersions["58.0.0"].androidClientUrl`, a
  GitHub release about 214 MB); `adb install -r` it.
- **Use localhost for both Metro and the API.** The PC's Wi-Fi address is slow from the emulator (420 ms a packet)
  and Expo Go would not reach an API on a different host than the bundle. What works: `adb reverse tcp:8081
  tcp:8081`, `adb reverse tcp:8000 tcp:8000`, start Expo with `--localhost` and the API address set for that run
  only (`$env:EXPO_PUBLIC_API_URL = 'http://localhost:8000/api'`; the variable wins over `.env`, which stays
  untouched), open `exp://localhost:8081`. In CI mode (`CI=1`) Metro does not reload edits: restart it.
- **The PC's Wi-Fi address changes** (192.168.1.5 one day, .16 the next): check `ipconfig` before blaming the app,
  and update the phone's `.env` when it moves.
- **adb hangs** after a long session (even `adb devices`): stop the old `adb.exe` and run `adb start-server`. Run adb
  calls with a time limit (`Start-Job` + `Wait-Job -Timeout`) so one hang does not block the session.
- **Typing a password:** the keyboard drops or changes characters when a whole password is sent at once. Send it
  one character at a time, read it from the seed file inside the script, reveal the box, compare it to the seed with
  `uiautomator dump` inside the same script (printing only "matches"), hide it again, then submit. A box that was
  half typed is cleared fastest by reopening the app.