# Laragon MySQL auto-backup fills drive C: (and the dumps are incomplete)

Laragon 2026 v8.6.1, MySQL 8.4.3, Windows 11. Last checked 2026-12-03 against Laragon 8.9.0.

## Symptom

C: keeps running out of space. `C:\laragon\backup\mysql` grows by about 4 GB a day.

- First time: 117 dumps, 187.9 GB, drive at 0 bytes free.
- After that cleanup: back to **54 dumps, 96 GB in one month**.

## Two bugs, both reported upstream

| Bug | Issue | Status 2026-12-10 |
| --- | --- | --- |
| Auto backup never deletes old dumps. `laragon.ini` has `BackupInterval=11` (hours) but no keep-last-N setting, although the docs say it keeps 5 | [leokhoa/laragon#1413](https://github.com/leokhoa/laragon/issues/1413), my workaround comment: [#issuecomment-7381333715](https://github.com/leokhoa/laragon/issues/1413#issuecomment-7381333715) | **Fixed in [8.10.0](https://github.com/leokhoa/laragon/releases/tag/8.10.0)** ([owner's comment](https://github.com/leokhoa/laragon/issues/1413#issuecomment-7527056392)): `BackupKeepLastN` under `[preferences]` in laragon.ini, default 5 |
| Dumps are silently incomplete: mysqldump fails with error 1449 (a view's DEFINER user doesn't exist locally), Laragon keeps the partial file | [leokhoa/laragon#1627](https://github.com/leokhoa/laragon/issues/1627) | **Closed, fixed in 8.10.0:** failure notifications plus details in `backup\error.log` |

**After upgrading to 8.10.0:** add `BackupKeepLastN=5` (or fewer) under `[preferences]` (Menu > Laragon > laragon.ini), wait for one
backup, check that old dumps get removed and `backup\error.log` stays empty, then delete the workaround task
(`Unregister-ScheduledTask -TaskName 'Laragon MySQL backup prune' -Confirm:$false`). Fix 1 (the local DEFINER user) is still
worth keeping: 8.10.0 reports the failure but can't make mysqldump succeed.

Done on this laptop 2026-12-10: `LaragonUpdater.exe` (sha256 matched the release; signed "DEVYRA LABS LLC", the same
publisher as the official 8.9.0 installer per [#1638](https://github.com/leokhoa/laragon/issues/1638), while older
`laragon.exe` builds are signed "KHOA LE NGOC") -> 8.10.0.31208, laragon.ini kept. Run silently
(`/SILENT /SUPPRESSMSGBOXES`) it exits with code 2 when nobody answers the UAC prompt; run it normally and click Yes.
`BackupKeepLastN=5` added. Laragon reads laragon.ini only at start, so the setting applies after its next restart; the
prune task stays until a backup after that restart proves the retention works.

Possibly linked: if Laragon only cleans up after a *successful* backup, a backup that always fails never cleans up.

## Check whether your dumps are complete

A complete mysqldump file ends with `-- Dump completed on ...`. Mine all ended at `USE \`sdslive\`;`, so every database after `sdslive` was missing from **every** backup.

```powershell
Get-ChildItem C:\laragon\backup\mysql -Filter 'mysql-*.sql' | ForEach-Object {
  $fs=[IO.File]::OpenRead($_.FullName); $fs.Seek(-400,'End')|Out-Null
  $b=New-Object byte[] 400; $fs.Read($b,0,400)|Out-Null; $fs.Close()
  "{0} complete={1}" -f $_.Name, ([Text.Encoding]::UTF8.GetString($b) -match 'Dump completed') }
```

## Fix 1: the missing DEFINER (makes the dumps complete)

Find views/routines whose definer doesn't exist on the local server (typical after importing a production dump):

```sql
SELECT table_schema, table_name, definer FROM information_schema.views v
WHERE NOT EXISTS (SELECT 1 FROM mysql.user u WHERE CONCAT(u.user,'@',u.host) = v.definer);
```

On this laptop: 10 views in `sdslive` with definer `sdsuser@localhost`. Fix without touching the views: create that user as a **locked** account (it can't log in, it only owns the views), with rights on that one schema:

```sql
CREATE USER 'sdsuser'@'localhost' IDENTIFIED BY '<random>' ACCOUNT LOCK;
GRANT SELECT, SHOW VIEW ON sdslive.* TO 'sdsuser'@'localhost';
```

Undo: `DROP USER 'sdsuser'@'localhost';`. Verified 2026-12-03: all 10 views return rows; `mysqldump -uroot --all-databases --single-transaction --routines --events` exits 0 and ends with `-- Dump completed` (132 s).

Don't re-create the views as `root` instead: the schema would then differ from production, and the next import brings the problem back.

## Fix 2: keep only the newest 5 dumps (until #1413 is fixed)

Script `C:\laragon\usr\prune-mysql-backups.ps1` (in `usr\`, which survives Laragon updates):

- deletes all but the newest 5 `mysql-*.sql` in `C:\laragon\backup\mysql`
- logs each deletion to `C:\laragon\backup\mysql\prune.log`
- logs a WARNING if the newest dump has no `Dump completed` line, so a broken backup is noticed

```powershell
param([string]$Dir = 'C:\laragon\backup\mysql', [int]$Keep = 5)
$log = Join-Path $Dir 'prune.log'
if (-not (Test-Path $Dir)) { exit 0 }
$files = Get-ChildItem $Dir -File -Filter 'mysql-*.sql' | Sort-Object LastWriteTime -Descending
foreach ($f in ($files | Select-Object -Skip $Keep)) {
    Remove-Item $f.FullName -Force
    Add-Content $log ("{0}  deleted {1} ({2:N0} MB)" -f (Get-Date -Format s), $f.Name, ($f.Length / 1MB))
}
# + incomplete-dump check on the newest file and log trimming (see the live script)
```

Scheduled task **"Laragon MySQL backup prune"** (current user, no admin), daily at 13:00 and at logon:

```powershell
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\laragon\usr\prune-mysql-backups.ps1"'
$t = @((New-ScheduledTaskTrigger -Daily -At 13:00), (New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME))
$s = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
Register-ScheduledTask -TaskName 'Laragon MySQL backup prune' -Action $a -Trigger $t -Settings $s -Force
```

Check it: `Get-Content C:\laragon\backup\mysql\prune.log -Tail 20`. Remove it: `Unregister-ScheduledTask 'Laragon MySQL backup prune'`.

Note: deleted dumps of this size skip the Recycle Bin, so deletion is permanent.

## When Laragon ships a fix

Check the [releases](https://github.com/leokhoa/laragon/releases) for "backup" / "retention". If a keep-last-N setting appears, set it to 5 and unregister the task. Updating: run `LaragonUpdater.exe` (installed 8.6.1, latest 8.9.0 on 2026-12-03).

## Where the other C: space goes (for next time)

C: is 643 GB. Large, legitimate users: Docker `docker_data.vhdx` (~24 GB), Android emulator images (`.android\avd`, `Sdk\system-images`, 2-4 GB each), `C:\laragon\data\mysql-8.4` (~7.7 GB). The S10 SD card backup is **not** on C: or D: (it's on the external E: drive).
