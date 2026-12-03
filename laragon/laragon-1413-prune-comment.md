Update from my side while waiting for a built-in fix. I checked the 8.7.0, 8.8.0 and 8.9.0 release notes and none of them mentions backup retention, so on 8.6.1 the folder had filled up again: **54 dumps, 96 GB in one month** (`BackupInterval=11`).

**Workaround for Windows users: keep the newest 5 dumps with a scheduled task**

Save as `C:\laragon\usr\prune-mysql-backups.ps1`:

```powershell
param([string]$Dir = 'C:\laragon\backup\mysql', [int]$Keep = 5)
if (-not (Test-Path $Dir)) { exit 0 }
Get-ChildItem $Dir -File -Filter 'mysql-*.sql' |
  Sort-Object LastWriteTime -Descending |
  Select-Object -Skip $Keep |
  Remove-Item -Force
```

Register it once (PowerShell, no admin needed). It runs daily and at logon:

```powershell
$a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\laragon\usr\prune-mysql-backups.ps1"'
$t = @((New-ScheduledTaskTrigger -Daily -At 13:00), (New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME))
Register-ScheduledTask -TaskName 'Laragon MySQL backup prune' -Action $a -Trigger $t `
  -Settings (New-ScheduledTaskSettingsSet -StartWhenAvailable) -Force
```

**Also check that your dumps are complete.** It's related to #1627. A good dump ends with `-- Dump completed on ...`. Mine all stopped at the same `USE` line because some views had a DEFINER user that doesn't exist locally. Creating that user as a locked account fixed it, without changing any views (mysqldump exit code 0, full dump):

```sql
CREATE USER 'sdsuser'@'localhost' IDENTIFIED BY '<random>' ACCOUNT LOCK;
GRANT SELECT, SHOW VIEW ON sdslive.* TO 'sdsuser'@'localhost';
```

To find views with a missing definer: `SELECT table_schema, table_name, definer FROM information_schema.views v WHERE NOT EXISTS (SELECT 1 FROM mysql.user u WHERE CONCAT(u.user,'@',u.host) = v.definer);`

A built-in "keep last N" option (applied even when a backup fails) would still be the real fix. Thanks @leokhoa for picking these up.
