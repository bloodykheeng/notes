# Screenshots folder slow to open: sort by year/month automatically

Windows 11. Set up 2026-12-03.

## Symptom

`Pictures\Screenshots` took a long time to open: Explorer spins while it builds thumbnails. It held **7,149 PNGs (2 GB) in one folder**, all named `Screenshot (N).png` by PrtSc / Win+PrtSc.

## Fix

1. Sort everything into `Screenshots\YYYY\MM-Month`, e.g. `Screenshots\2026\12-December\Screenshot (7150).png`. Month is taken from the file's last-write time.
2. A background watcher moves each new screenshot there about 5 seconds after it's saved (PrtSc, Win+PrtSc, and Snipping Tool's `Screenshot 2026-12-03 171500.png` autosaves).

Moving files doesn't affect Windows' `Screenshot (N)` counter (`ScreenshotIndex` in the registry), so numbering keeps going.

Script: `C:\Users\bk\Scripts\screenshot-organizer.ps1`
- `-Once` sorts what's there now and exits.
- With no switch, it sorts, then watches with `FileSystemWatcher.WaitForChanged` (blocking, ~0 CPU; re-sweeps every 10 min as a fallback).
- It reads the real Screenshots path from the registry (`User Shell Folders` → `{B7BEDE81-DF94-4682-A7D8-57A52620B86F}`).
- Only image/video files are moved; `desktop.ini` stays.
- A file still being written is skipped and retried on the next pass.
- Name clashes get ` (1)`.

```powershell
param([switch]$Once)
$root = [Environment]::ExpandEnvironmentVariables(
  (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{B7BEDE81-DF94-4682-A7D8-57A52620B86F}')
if (-not $root -or -not (Test-Path $root)) { $root = Join-Path $env:USERPROFILE 'Pictures\Screenshots' }
$exts = '.png','.jpg','.jpeg','.gif','.bmp','.mp4'
function Move-Screenshots([int]$MinAgeSeconds) {
  $cut = (Get-Date).AddSeconds(-$MinAgeSeconds)
  Get-ChildItem -LiteralPath $root -File -Force -EA SilentlyContinue |
    Where-Object { $exts -contains $_.Extension.ToLower() -and $_.LastWriteTime -lt $cut } |
    ForEach-Object {
      $d = $_.LastWriteTime
      $dest = Join-Path $root ('{0}\{1:00}-{2}' -f $d.Year, $d.Month, $d.ToString('MMMM',[Globalization.CultureInfo]::InvariantCulture))
      if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
      $target = Join-Path $dest $_.Name; $i = 1
      while (Test-Path -LiteralPath $target) { $target = Join-Path $dest ('{0} ({1}){2}' -f $_.BaseName, $i++, $_.Extension) }
      try { Move-Item -LiteralPath $_.FullName -Destination $target -EA Stop } catch { }
    }
}
Move-Screenshots 0
if ($Once) { return }
$w = New-Object IO.FileSystemWatcher $root; $w.IncludeSubdirectories = $false
while ($true) {
  $r = $w.WaitForChanged([IO.WatcherChangeTypes]::Created -bor [IO.WatcherChangeTypes]::Renamed, 600000)
  if (-not $r.TimedOut) { Start-Sleep -Seconds 5 }
  Move-Screenshots 3
}
```

Scheduled task **"Screenshot organizer"**: at logon, current user, hidden, no time limit, restarts up to 3 times if it dies.

```powershell
$a = New-ScheduledTaskAction -Execute 'C:\Windows\System32\conhost.exe' -Argument '--headless powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Users\bk\Scripts\screenshot-organizer.ps1"'
$t = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$s = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
Register-ScheduledTask -TaskName 'Screenshot organizer' -Action $a -Trigger $t -Settings $s -Force
Start-ScheduledTask 'Screenshot organizer'
```

**Why `conhost.exe --headless` (fixed 2026-12-04):** the first version ran `powershell.exe -WindowStyle Hidden`
directly, and after every sign-in an **empty Windows Terminal window** stayed open. When Windows Terminal is the
default terminal app, Windows hands the new console to Terminal (`WindowsTerminal.exe -Embedding` +
`OpenConsole.exe -Embedding`, started a few seconds after the task), and Terminal opens a window *before* PowerShell
reads `-WindowStyle Hidden`. So the flag does nothing, and the window stays for as long as the watcher runs, which
here is the whole session. `conhost.exe --headless <command>` creates the console with no window at all, so Terminal
never gets involved. The same applies to **every** logon/daily PowerShell task (here also "Laragon MySQL backup
prune"). Fix an existing task in place:

```powershell
$t = Get-ScheduledTask 'Screenshot organizer'
Set-ScheduledTask -TaskName $t.TaskName -Action (New-ScheduledTaskAction -Execute 'C:\Windows\System32\conhost.exe' `
    -Argument ('--headless powershell.exe ' + $t.Actions[0].Arguments))
```

Test: stop the old powershell process (the empty Terminal window closes with it), `Start-ScheduledTask`, and check that
`Get-Process WindowsTerminal` finds nothing while the new `conhost.exe --headless` + `powershell.exe` pair runs.
Other ways: a `wscript.exe` + VBS launcher (`Run ..., 0`), or setting the default terminal back to "Windows Console
Host" (affects all consoles).

## Result

- The first sort moved 7,149 files in 28 s into 16 month folders. The busiest month (2026-11) has 1,488.
- Test: a file dropped into the root was moved to `2026\12-December` within seconds.

## Notes

- **Newest screenshot:** open the current month's folder. To drag one into a chat, use Win+Shift+S, which also copies to the clipboard, and paste with Ctrl+V. That doesn't depend on the file location.
- **Check it's running:** `(Get-ScheduledTask 'Screenshot organizer').State` should say `Running`.
- **Stop it:** `Stop-ScheduledTask 'Screenshot organizer'; Unregister-ScheduledTask 'Screenshot organizer'`. The folders stay as they are.
- **Busy months are still slow.** If a month folder is slow, switch Explorer to Details view (thumbnails are what's slow), or sort by day as well (change the folder format to `{0}\{1:00}-{2}\{3:dd}`).
