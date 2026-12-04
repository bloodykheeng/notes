# Chrome: "choose a profile" pops up a few seconds after you already opened Chrome (Windows)

Seen 2026-12-04, Chrome 158, Windows 11 26H2, two Chrome profiles (both signed in).

## Symptom

After a restart, Chrome is opened from the taskbar right away and restores the last tabs. A few seconds later,
while you're using it, the profile picker window pops up ("choose a profile" / Google account). Picking your profile
just closes it. It happens on every restart.

## Cause

- Chrome on Windows can open itself in the **foreground at sign-in** (feature from early 2026,
  [9to5Google](https://9to5google.com/2026/02/11/chrome-on-windows-auto-launch-browser-foreground-at-startup/)). It
  registers a Run-key entry:
  `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\GoogleChromeAutoLaunch_<hash>` =
  `"...\chrome.exe" --startup-foreground-launch` (Chromium: `StartupLaunchManager`, pref `kForegroundLaunchOnLogin`).
- Windows starts Run-key apps a few seconds **after** the desktop appears. Open Chrome yourself first, and the late
  sign-in launch goes to the Chrome that's already running.
- With 2+ profiles and the picker set to "show on startup" (`Local State` > `profile.picker_shown: true`), that
  startup launch shows the profile picker, even though a window is already open. That last part looks like a Chrome
  bug. Report draft: S10 project `6_notes/github_issues/chromium_login_autolaunch_profile_picker_over_open_window.md`
  (Chromium bugs go to issues.chromium.org, not GitHub). Searched there 2026-12-04: no existing report. Not filed
  yet: the tracker first asks you to accept the Google IssueTracker Terms of Service, and the user has to accept
  those themselves.

How it was found:

```powershell
Get-CimInstance Win32_StartupCommand | ? Command -match chrome          # the GoogleChromeAutoLaunch_... entry
$all = Get-CimInstance Win32_Process                                     # browser process = chrome.exe without --type=
$all | ? { $_.Name -eq 'chrome.exe' -and $_.CommandLine -notmatch '--type=' } | select ProcessId,CreationDate,CommandLine
(Get-Content "$env:LOCALAPPDATA\Google\Chrome\User Data\Local State" -Raw | ConvertFrom-Json).profile.info_cache.PSObject.Properties.Name
```

Only the taskbar process (`--source-shortcut-location=taskbar`, parent explorer) was left running. The second
`chrome.exe` hands its command to the running browser and exits, which is why it's easy to miss.

## Fix (pick one)

- If you open Chrome yourself anyway: turn off **Google Chrome** in Windows Settings > Apps > Startup (or Task
  Manager > Startup apps), or turn off Chrome's own "open at sign-in" setting.
- Or keep the sign-in launch but stop the picker: in the profile picker, untick **Show on startup**. Chrome then
  opens the last-used profile.
