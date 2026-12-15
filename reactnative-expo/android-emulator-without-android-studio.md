# Testing an Expo app on the Android emulator, without opening Android Studio

**For the AI agent**, when my phone is not plugged in ("I want to remove the phone and do other stuff"). Android
Studio installed an emulator; it runs on its own from the command line, with **no window**, and adb drives it exactly
like my phone: screenshots, taps, typing, `uiautomator dump`. Written after Kheengz, 15 Dec 2026, where getting it
right took an hour; with this it takes minutes. The phone itself: [test-on-a-usb-phone-with-adb.md](test-on-a-usb-phone-with-adb.md).
Memory on this 16 GB PC: [../ai-agents/dev-pc-memory-and-servers.md](../ai-agents/dev-pc-memory-and-servers.md).

## What is installed

| Thing | Where |
| --- | --- |
| The emulator | `%LOCALAPPDATA%\Android\Sdk\emulator\emulator.exe` (list devices: `emulator -list-avds`) |
| The device | `Pixel_9_Pro` (Android 17, API 37, Google Play image, 1280x2856 by default) |
| adb | `C:\scrcpy-win64-v3.3.1\adb.exe` (the same one used for the phone) |
| Screenshot helper | a small `shot.ps1` in the session's scratchpad: `screencap`, `pull`, scale to 360 px wide |

It looks like plain Pixel Android (Roboto, Gboard), not my Samsung's One UI, and it draws in software, so it is
less smooth. Good for checking that things **work**; the **look** is checked on the real phone.

**Lighter options looked at:** Google's "ATD" test images use less memory (about 1 GB to download, made for
automated tests). Gaming emulators (LDPlayer, BlueStacks) are not for development. Windows Subsystem for Android
was retired in March 2025.

## The steps

### 1. Make room first

Check free memory (`(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB`, GB). The emulator lean takes
about **2.9 GB**; with the API, the queue and Expo you need **about 4 GB free**. If there is not, ask me to close
Chrome, ChatGPT or Task Manager (they are mine; close them only when I say so). Stop `next dev`.

### 2. Start it lean, with no window

```powershell
$emu = "$env:LOCALAPPDATA\Android\Sdk\emulator\emulator.exe"
Start-Process -FilePath $emu -WindowStyle Hidden -ArgumentList '-avd','Pixel_9_Pro','-no-window','-no-audio',
  '-no-boot-anim','-no-snapshot','-gpu','swiftshader_indirect','-memory','1536','-skin','720x1600','-cores','2'
```

Defaults (`-memory 2048`, full 1280x2856 screen) took **3.4 GB** and left 0.6 GB free. Then wait for the boot
(about 60 s):

```powershell
$adb = 'C:\scrcpy-win64-v3.3.1\adb.exe'
for ($i = 1; $i -le 90; $i++) { if ("$(& $adb -s emulator-5554 shell getprop sys.boot_completed 2>$null)".Trim() -eq '1') { "booted"; break }; Start-Sleep 5 }
```

### 3. The right Expo Go

Expo Go must match the project's SDK, or the app says "Project is incompatible with this version of Expo Go". Check
what is there and what is needed:

```powershell
& $adb shell dumpsys package host.exp.exponent | Select-String versionName
(Invoke-WebRequest https://api.expo.dev/v2/versions/latest -UseBasicParsing).Content | ConvertFrom-Json |
  ForEach-Object { $_.data.sdkVersions.'58.0.0'.androidClientUrl }
```

The link is a GitHub release (Expo Go 58.0.7: 214 MB). Download it into its own folder in the scratchpad and
`& $adb install -r <apk>`. Part of "test it"; say what you install, no need to ask (my rule).

### 4. Point everything at localhost

From the emulator, my PC's Wi-Fi address is slow (420 ms a packet) and Expo Go did not reach an API on a different
host from the one serving the app. What works:

```powershell
& $adb reverse tcp:8081 tcp:8081      # Metro
& $adb reverse tcp:8000 tcp:8000      # the API
# API: php artisan serve --host=0.0.0.0 --port=8000 ; queue: php artisan queue:work
cd <mobile app>; $env:CI = '1'; $env:EXPO_PUBLIC_API_URL = 'http://localhost:8000/api'; npx expo start --port 8081 --localhost
```

The variable set for this run wins over `.env`, which stays as it is for the phone. Then open the app:

```powershell
& $adb shell am start -a android.intent.action.VIEW -d "exp://localhost:8081" host.exp.exponent
```

The first bundle takes about 2 minutes; `logcat -s ReactNativeJS:V` shows `Running "main"` when it is up. Expo Go
opens its developer menu the first time: press Back (`keyevent 4`). In CI mode Metro does not reload edits: stop it
and start it again.

### 5. Sign in without showing the password

Read the password from the project's seed inside the script and never print it. Send it **one character at a
time** (sent whole, the keyboard dropped or changed characters), then check it before submitting: tap the eye to
show it, `uiautomator dump`, compare the box's text with the seed inside the same script (print only "matches"),
tap the eye again, press Enter. Move between boxes with Enter (Next), not taps: the page scrolls when the keyboard
opens and a tap lands on the wrong box. A box half typed is cleared fastest by reopening the app.

### 6. Test, then stop everything

Taps and screenshots as on the phone. When done, stop what you started:

```powershell
& $adb reverse --remove-all
& $adb -s emulator-5554 emu kill          # or, if adb hangs: Stop-Process on qemu-system-x86_64-headless and emulator
```

Then stop Expo (the whole tree, check port 8081 is free), the API and the queue, and say what still runs.

## When it goes wrong

| What you see | Why | Fix |
| --- | --- | --- |
| "Project is incompatible with this version of Expo Go" | Expo Go older than the project's SDK | Step 3 |
| "System UI isn't responding" | The emulator is short of memory or still starting | Tap Wait; start it lean (step 2) |
| "Failed to download remote update" in Expo Go's error log | Expo serves the bundle from the PC's Wi-Fi address, which is slow from the emulator | `--localhost` and `adb reverse tcp:8081` |
| "No connection to Kheengz" and nothing in the API log | The API is on another host than the app, or the slow Wi-Fi route | API on localhost through `adb reverse tcp:8000` (step 4) |
| `adb devices` hangs | An old adb server from a long session | Stop every `adb.exe`, `adb start-server`; run adb with a time limit (`Start-Job` + `Wait-Job -Timeout`) |
| The emulator's memory in Task Manager drops below 1 GB, everything is slow | Windows pushed it to disk | Free memory, or stop and start it lean |
| The phone's app stops connecting after a day | The PC's Wi-Fi address changed (192.168.1.5, then .16) | `ipconfig`, then the phone's `.env` |
