# Custom Windows boot logo with HackBGRT (HP Pavilion, Secure Boot + BitLocker on)

Replace the maker's logo (the HP logo above the Windows spinner) with your own image, on a laptop that keeps
**Secure Boot on** and **BitLocker on**. Done 2026-12-04 on an HP Pavilion Laptop 15-eg0xxx (BIOS F.44,
Windows 11 26H2, one NVMe disk). Tool: [Metabolix/HackBGRT](https://github.com/Metabolix/HackBGRT) v2.6.0.

## What it is

- At boot the firmware draws its logo from the ACPI **BGRT** table. Windows keeps showing that image under the
  spinner. HackBGRT is a small UEFI program that runs **before** Windows Boot Manager, replaces the BGRT image in
  memory, then starts the normal Windows loader (`boot=MS` in `config.txt`). Nothing in the firmware is changed.
- The HP logo still flashes for a moment before HackBGRT runs. That's expected (README: it can't change without
  modifying firmware).
- The default install leaves `\EFI\Microsoft\Boot\bootmgfw.efi` alone and adds its own boot entry first in the
  order. So **F9 at power-on > Windows Boot Manager** always boots Windows the old way.

## Read before doing it

| Risk | What happens | What we did |
| --- | --- | --- |
| **BitLocker** (TPM protector) | A new program in the boot chain changes the TPM measurements, so the next boot asks for the 48-digit recovery key | Saved the C: and D: recovery keys off the laptop first (`manage-bde -protectors -get C: -Type RecoveryPassword`, shown in an admin window, never written to a file). Then `manage-bde -protectors -disable C: -RebootCount 3`. BitLocker re-seals to the new boot path when it resumes |
| **Windows Hello PIN + fingerprint** | **Happened here.** After the first boot through HackBGRT the PIN tile does nothing (no box, no keyboard) and fingerprint doesn't sign in. Only the password works ([#218](https://github.com/Metabolix/HackBGRT/issues/218)). Details in "Windows Hello after HackBGRT" below | **Know your account password before rebooting** (it took several tries to remember it here). Then set the PIN up again |
| **Secure Boot** | HackBGRT isn't Microsoft-signed. It boots through Red Hat's *shim* (Microsoft-signed); the first boot shows "Verification failed" and you approve HackBGRT in MokManager | Enroll **hash** of `EFI\HackBGRT\grubx64.efi` (safer than trusting the author's key). Steps below |
| Shim SBAT revocation | Windows update KB5041585 (Aug 2024) blocked old shims: "Verifiying shim SBAT data failed: Security Policy Violation" (issue #197) | v2.5.1+ ships shim 15.8; v2.6.0 ships shim **16.1** |
| HP ignores the new entry | HP firmware may reset BootOrder and boot Windows directly; then the log is empty and the HP logo stays (issues #243, #160) | If so: F10 BIOS setup > boot options > put HackBGRT above Windows Boot Manager (on some HPs the list is under "UEFI Hard Drive") |
| Big Windows updates | Can restore the boot order / loader | Reinstall (setup option "install files" or the batch command below) |
| Anti-cheat with TPM attestation | Can fail (FACEIT, issue #252) | Not used here |

## Checks before installing (all read-only)

```powershell
# no admin
(Get-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State).UEFISecureBootEnabled   # 1
$sh = New-Object -ComObject Shell.Application
$sh.NameSpace('C:\').Self.ExtendedProperty('System.Volume.BitLockerProtection')                    # 1 = on
# admin
Confirm-SecureBootUEFI
[Text.Encoding]::ASCII.GetString((Get-SecureBootUEFI db).Bytes).Contains('Microsoft Corporation UEFI CA 2011')
Get-BitLockerVolume | select MountPoint, ProtectionStatus, @{n='p';e={$_.KeyProtector.KeyProtectorType}}
mountvol S: /s; Get-PSDrive S; mountvol S: /d      # ESP free space
bcdedit /enum firmware
```

This laptop: Secure Boot on; db has **both** Microsoft third-party CAs (UEFI CA 2011 and 2023), so shim loads.
Some Secured-core PCs ship without the third-party CA, and then shim can't load at all. ESP 100 MB with 61 MB free
(HackBGRT needs ~3 MB). C: = TPM + recovery password; D: = recovery password + auto-unlock (from C:), so pausing
C: is enough.

## The image

- 24-bit BMP with a 54-byte header (Pillow's `img.save('x.bmp')` from an RGB image writes exactly that). The
  installer also converts PNG/JPEG/GIF.
- Drawn on black. Keep the edges pure black so it blends into the boot screen, and keep it well under the boot
  resolution (HackBGRT logs the resolution it got: 1920x1080 here).
- **Position:** `x`/`y` are the image **centre**, as fractions of the screen (or pixels from the centre without the
  dot). The default `y=.382` (golden ratio) looked too high: the log said `BMP 1000x320, center (0, -127) = corner
  (460, 253)`, so the logo sat in the upper third and didn't look like a real OEM logo. Now
  `image= x=.5 y=.5 path=splash.bmp` (centre at 540 px on 1080, the Windows spinner stays below it). Vendor logos
  are usually around the middle. Confirmed on the next boot: looks centred.
- Changing the image or config later: edit `config.txt` / `splash.bmp` in the setup folder, then (admin)
  `setup.exe batch allow-bitlocker install`. That copies the files only; the boot entry and the enrolled MOK hash
  stay valid because `grubx64.efi` is the same file. Restart to see it.
- Ours: `5_customization/laptop_boot_logo/make_logo.py` in the S10 project folder. 1000x320, Montserrat ExtraBold
  "bloodykheeng" in a red gradient with a blurred red glow, a thin red line, and "HP PAVILION · WINDOWS 11" in
  letter-spaced Montserrat Light. Same style as the phone's up_param logo.

## Install (what was run)

1. Download `HackBGRT-2.6.0.zip` from the GitHub release and check sha256
   `6204911d777ac03e514b90126568ef6faa1d477779b31c536b142dba92f4a2c0`.
2. Put the custom `splash.bmp` in the extracted folder (default kept as `splash_default.bmp`). `config.txt` stays
   default: `boot=MS`, `image= path=splash.bmp`, `resolution=0x0`, `log=1`.
3. Dry run first (admin): `setup.exe batch dry-run install enable-bcdedit`. It lists the files it would copy and
   stops at "Error: Aborting because of BitLocker." (its own safety check).
4. Admin:
   ```
   manage-bde -protectors -disable C: -RebootCount 3      # "Protection Off (3 reboots left)"
   setup.exe batch install enable-bcdedit                   # copies files; still aborts on BitLocker
   setup.exe batch allow-bitlocker enable-bcdedit           # creates the entry
   ```
   The installer checks "is the drive encrypted", not "is protection paused", so `allow-bitlocker` is needed even
   after suspending. Only use it once the recovery key is saved and protection is off.
5. Result: `A:\EFI\HackBGRT\` = `loader.efi` (shimx64), `grubx64.efi` (HackBGRT), `mmx64.efi` (MokManager),
   `certificate.cer`, `config.txt`, `splash.bmp`. `bcdedit /enum firmware` shows a new "HackBGRT" entry
   (`\EFI\HackBGRT\loader.efi`) first, then `{bootmgr}`. Log: "HackBGRT boot entry is enabled correctly."
6. Restart with **Restart** (not Shut down, because Fast Startup can skip a real boot).

## First boot: MokManager (one time)

1. Blue/black screen "Verification failed: (0x1A) Security Violation" > **OK**, Enter.
2. "Press any key to perform MOK management" > press a key within 5 s (missed it: it boots Windows normally; just
   restart and try again).
3. **Enroll hash from disk** > the disk > `EFI/` > `HackBGRT/` > **`grubx64.efi`** > View key 0 (Enter) >
   **Continue** > **Yes** > **Reboot**.
4. Next boot: HP logo for a moment, then the custom logo above the spinner.

## After it works

- Check the boot log: `setup.exe batch show-boot-log` (needs `log=1`). Empty log = HackBGRT didn't run (BootOrder
  reset, see the HP row above).
- Turn BitLocker back on: `manage-bde -protectors -enable C:` (it also resumes by itself after 3 reboots). Check
  `manage-bde -status C:` = Protection On. If the recovery screen ever appears after this, type the saved key;
  BitLocker re-seals on the next start.

## Windows Hello after HackBGRT (PIN and fingerprint stop working)

What it looked like (first boot with the logo, 2026-12-04):

- The PIN option is on the sign-in screen, but clicking it does nothing: no PIN box, no on-screen keyboard.
- Fingerprint doesn't sign in.
- Only the **password** works: *Sign-in options* > key icon. **Write the password down / be sure of it before the
  first reboot.** Without it you're stuck until you boot Windows Boot Manager from F9.

What the logs say:

- `Microsoft-Windows-HelloForBusiness/Operational` **7002** at boot: "Failed to load an existing Windows Hello
  container".
- `Microsoft-Windows-Biometrics/Operational` **1004**: "successfully identified" the user. So the ELAN sensor works;
  the Hello container behind both PIN and fingerprint is what fails.
- Hello is VBS-protected on this laptop: `HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\WindowsHello`
  Enabled=1 Running=1, `Win32_DeviceGuard` VBS status 2.

Why (best explanation, not proven): VBS keeps its secrets sealed to the TPM's Secure Boot measurements (PCR 7).
Booting through shim changes PCR 7 (a different signer in the chain plus shim's own entries), so the old container
can't be unsealed. HackBGRT's README lists "Windows PIN unlock method" under TPM problems; the maintainer closed
#218 as unavoidable and asked people to report a working fix. One comment there says to turn Secure Boot off and on;
not needed (Secure Boot stayed on here) and it would change PCR 7 again.

Fix (PIN, **confirmed**): sign in with the password, then Settings > Accounts > Sign-in options > PIN (Windows Hello) >
**I forgot my PIN** (or Remove, then Set up). The new container is made under the HackBGRT boot path. After the
restart: `HelloForBusiness` 8002 "Successfully loaded an existing hardware Windows Hello container", and the PIN signs
in. BitLocker resumed on the same boot (the "BitLocker on C: stopped / Resume" notification) and the PIN still works.
If you boot Windows Boot Manager directly (F9) or uninstall HackBGRT, expect to do it once more.

**Fingerprint trap: don't turn on "Enhanced sign-in security" with a reader that doesn't support it.** While setting
the PIN and fingerprint up again, the user also turned on **Enhanced sign-in security** (ESS) in Sign-in options. That
switch is what asked for the restart. After the restart the fingerprint option was gone from the sign-in screen (PIN
and password only). Not caused by HackBGRT:

```text
Biometrics/Operational 1116 (ESS state), before 21:42 vs after:
  Blocked non ESS fpr: false -> true    Non VBS Bio Enrollments: true -> false    Is device ESS state default: true -> false
Biometrics/Operational 1109: failed to configure a Biometric Unit for sensor: ELAN WBF Fingerprint Sensor ... 0x80098057
Biometrics/Operational 1600: failed to start its secure component. Reason 12, 0x80070032 (not supported)
HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\WindowsHelloSecureBiometrics  Enabled = 1
```

The ELAN WBF sensor (USB 04F3:0C00) has no ESS support, so ESS blocks it. Way back: Settings > Accounts > Sign-in
options > Additional settings > turn **Enhanced sign-in security** off again (on some builds it's shown as "Sign in
with an external camera or fingerprint reader" = On). The user does this in Settings because it's a security
setting. Then restart and set up the fingerprint again. **Confirmed 2026-12-04:** with ESS off
again, the fingerprint signs in.

Reported for future users:
[HackBGRT#218 comment](https://github.com/Metabolix/HackBGRT/issues/218#issuecomment-7421501014) (password first,
event 7002, re-create the PIN, the ESS fingerprint trap). Then post on #218 (draft in the S10 project,
`6_notes/github_issues/github_hackbgrt_218_pin_fingerprint_comment.md`).

**"Realtek ... is preventing restart"** on the restart screen: a Realtek audio helper app that doesn't close fast
enough. Windows restarts anyway after a few seconds. Not related to HackBGRT.

## Animation? (BGRT is one still image)

- The BGRT table holds a single bitmap that the firmware/Windows draws once, so the boot logo **can't animate**
  (HackBGRT just swaps the bitmap). The only built-in variety: several `image=` lines in `config.txt`, and one is
  picked at random each boot (`n=` = weight).
- An animated pre-Windows logo would need your own UEFI program (Secure Boot hash enrollment again, slower boot),
  and the Windows spinner screen would cover it anyway. Not worth it.
- What works instead: a **sign-in intro**. `5_customization/laptop_boot_logo/intro/bloodykheeng_intro.ps1` in the
  S10 project is a 3.7 s fullscreen WPF animation in Windows PowerShell 5.1 (no downloads). The motion is from
  [YashMakan/awesome-splash-animations](https://github.com/YashMakan/awesome-splash-animations) (Netflix: each
  stroke wiped in from one side, letter after letter, then a pop), same idea as Letshego's Android splash
  ([../flutter/android-animated-splash.md](../flutter/android-animated-splash.md)):
  - one `TextBlock` per letter: each letter's `OpacityMask` is a `LinearGradientBrush` (white, then transparent)
    whose stop offsets go from bottom to top. That's the wipe. Plus a `TranslateY` 34 to 0 with `BackEase`,
    staggered 75 ms;
  - after the last letter, a 1.045 scale pop (`AutoReverse`), and a red `DropShadowEffect` glow flares (blur 6, then
    46, then 26);
  - the red line grows from the centre (`ScaleX` 0 to 1, `QuinticEase`), and the letter-spaced subtitle slides up;
  - a light sweep across the letters only (a rectangle with an `OpacityMask` = `VisualBrush` of the letters);
  - zoom to 1.12 and fade out. `AllowsTransparency` window, `Topmost`, any key or click skips.
  - Montserrat as a per-user font: `FontFamily("file:///C:/Users/<u>/AppData/Local/Microsoft/Windows/Fonts/Montserrat-ExtraBold.ttf#Montserrat")` + `FontWeight=ExtraBold`.
  - `-Capture <dir>` saves PNG frames with `RenderTargetBitmap`, so you can check the motion without screen
    recording.
  - `install_intro_task.ps1` registers it as a logon task through `conhost.exe --headless` (no terminal window);
    `-Remove` takes it out.

## Undo

- `setup.exe batch uninstall` (admin): removes the entry and `\EFI\HackBGRT`.
- Can't get into Windows: F9 at power-on > **Windows Boot Manager**, then uninstall.
- The MOK hash stays enrolled in shim's list (harmless). Remove it with `mokutil` from Linux, or MokManager >
  Delete MOK, if you want it gone.

**Not caused by HackBGRT (checked 2026-12-09):** a laptop battery stuck at 4% / hot in the bag a few days after
installing it was a worn battery plus the power key set to Sleep (Modern Standby). See
[laptop-battery-not-charging-sleep-heat.md](laptop-battery-not-charging-sleep-heat.md).
