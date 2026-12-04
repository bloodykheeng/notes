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
| Windows Hello PIN | May say "PIN unavailable" (TPM-bound, issue #218) | Know the account password before rebooting |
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
- Drawn on black, centred at `x=.5 y=.382` by default (just above the spinner). Keep the edges pure black so it
  blends into the boot screen, and keep it well under the boot resolution (HackBGRT logs the resolution it got).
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

## Undo

- `setup.exe batch uninstall` (admin): removes the entry and `\EFI\HackBGRT`.
- Can't get into Windows: F9 at power-on > **Windows Boot Manager**, then uninstall.
- The MOK hash stays enrolled in shim's list (harmless). Remove it with `mokutil` from Linux, or MokManager >
  Delete MOK, if you want it gone.
