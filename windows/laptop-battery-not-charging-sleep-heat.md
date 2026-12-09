# Laptop battery at 4% and "plugged in, not charging", hot in the bag (HP Pavilion 15-eg0, 2026-12-09)

HP Pavilion Laptop 15-eg0xxx, Windows 11, Modern Standby (S0 Low Power Idle) machine. Symptoms:
- Charger in all day, battery stays at 4-5%. The day before, it only charged after moving to another wall socket.
- Hot in the bag after "pressing the power key to hibernate" and putting it away.
- Suspicion: the HackBGRT boot logo ([custom-boot-logo-hackbgrt.md](custom-boot-logo-hackbgrt.md), installed 2026-12-04) broke something.

**Verdict:** a worn and now failing battery, plus the power key being set to **Sleep** (not hibernate). HackBGRT isn't
involved: it runs for a second at power-on, swaps the BGRT image and chain-loads Windows Boot Manager. Charging is done by the
embedded controller (EC), and nothing of HackBGRT runs while the laptop sleeps or charges.

## How it was diagnosed (all read-only)

```powershell
# live state: PowerOnline=True + Charging=False + ChargeRate 0 = "plugged in, not charging"
Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus |
  Select-Object PowerOnline,Charging,ChargeRate,RemainingCapacity,Voltage
Get-CimInstance Win32_Battery | Select-Object EstimatedChargeRemaining,DesignVoltage
# history: power states per transition, capacity per week, life estimates
powercfg /batteryreport /output "$env:TEMP\battery.html"              # whole history
powercfg /batteryreport /output "$env:TEMP\battery14.html" /duration 14
# what the power button / lid / standby really do (button settings are hidden from powercfg /q here)
$b='HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\381b4222-f694-41f0-9685-ff5bb260df2e\4f971e89-eebd-4455-a8de-9e59040e7347'
Get-ItemProperty "$b\7648efa3-dd9c-4e3e-b566-50f929386280"   # power button: 0 nothing, 1 sleep, 2 hibernate, 3 shut down
Get-ItemProperty "$b\5ca83367-6e45-459f-a27b-476b1d01c936"   # lid close, same values
powercfg /q SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE             # "Hibernate after" (0x7fffffff = never)
# what actually happened: Kernel-Power 506/507 (Modern Standby in/out, reason), 42/107 (real sleep/hibernate),
# 41 + EventLog 6008 (lost power), 524 (critical battery), 187 (a program called SetSuspendState)
Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=(Get-Date).AddDays(-3);
  ProviderName='Microsoft-Windows-Kernel-Power','EventLog'} | Where-Object Id -in 41,42,107,506,507,524,6008,187
```

What it showed:

| Finding | Evidence |
| --- | --- |
| Long-term wear | Full charge capacity 27.2 Wh (Sep 2025) -> 20.0 Wh (Feb 2026) -> 18.5 Wh (Oct 2026 on). HP reports "design capacity" = full charge capacity, so the report's health % is useless; the stock HT03XL is 41 Wh, so ~45% left |
| Collapse from 2026-12-06 | 33% -> 6% in 5.5 min, 22% -> 6% in 1 min; the report's "active at full charge" estimate fell to 0:02-0:04 per day |
| Not charging | PowerOnline True, Charging False, ChargeRate 0 for 10 h; Voltage stuck at exactly DesignVoltage (11512 mV) = the EC wasn't reading the pack |
| Power key = Sleep | Power button AC=1 DC=1, lid DC=1, "Hibernate after" on battery = never. Kernel-Power 506 "entering Modern Standby, Reason: Power Button" |
| Heat in the bag | 2026-12-07 23:20 Modern Standby on battery, then 41/6008 (lost power), restart 23:57 at 68% from 100% an hour earlier. 2026-12-09 10:39 Modern Standby, 10:41 lost power again |
| The only real hibernates | event 187 (SetSuspendState) + boot type 0x1 on resume: 2026-12-03 and 2026-12-08 only |

Modern Standby isn't S3 sleep: the CPU keeps waking for network, updates and mail ("Connectivity state in standby:
Connected"). In a closed bag with no airflow it heats up, and on a dying battery it drains to zero and loses unsaved work.
Resume is instant with fingerprint, so it looks like hibernate.

## Fixes

1. **EC reset brought charging back:** unplug the charger, hold the power button ~15-30 s (laptop off), plug in (another
   socket). After that: `Charging True`, 4% -> 20%, and Voltage reads real values (12453 mV) again.
2. **Power key = Hibernate, lid = Sleep, hibernate after 30 min of sleep on battery** (2026-12-10, user-approved):
   ```powershell
   powercfg /setacvalueindex SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 2
   powercfg /setdcvalueindex SCHEME_CURRENT SUB_BUTTONS PBUTTONACTION 2
   powercfg /setdcvalueindex SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE 1800
   powercfg /setactive SCHEME_CURRENT
   ```
   Hibernate writes RAM to disk and powers off: no heat, no drain, nothing lost; resume takes ~10-15 s, then fingerprint.
3. Still to do: HP PC Hardware Diagnostics (F2 at power-on > Component Tests > Power > Battery: OK / Calibrate / Replace),
   check for swelling (bulging bottom, lifting touchpad), and most likely a new **HT03XL** (11.55 V, 41 Wh) battery.
   A weak wall socket or charger can also stop charging (it charged again after a socket change).

| Sleep (Modern Standby) | Hibernate |
| --- | --- |
| Instant resume, keeps waking for network/updates | ~10-15 s resume, fully off |
| Uses battery (30-60% overnight here), can heat in a bag | No drain, no heat |
| Battery dies = unsaved work lost | State is on disk already |
