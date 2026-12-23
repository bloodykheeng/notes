# Galaxy S10 (SM-G973F): ExtremeROM to YuROM Ultra, custom boot logo, bootloop guard

How the Exynos Galaxy S10 went from ExtremeROM Nexus to **YuROM Ultra V35 R34 (One UI 9, Android 17)**
in November 2026. Every wall we hit is here, with the cause and the fix, plus the custom boot logo and a
Magisk module that ends the "battery died, now it bootloops" problem.

Everything from that job (ROM zips, patched installer, backups, logo, modules) is on the PC in
`D:\OS\S10 custom rom\`.

---

## The device and the words

| Thing | Value / meaning |
| --- | --- |
| Phone | SM-G973F/DS (Exynos 9820), codename `beyond1lte` / `beyond1` |
| Bootloader | `G973FXXSHHWI1` (revision **H**: the 5th character after `G973FXX` is S/U, then the revision letter) |
| Odin | Samsung's PC flasher. `.tar` files go in **AP** (BL/CP/CSC only for full firmware) |
| TWRP | Custom recovery. Boot into it with **Vol Up + Bixby + Power** |
| Download mode | **Vol Down + Bixby** and plug in the USB cable (or from TWRP: Reboot > Download) |
| Force restart | Hold **Vol Down + Power** |
| vbmeta | Verified-boot metadata. Custom ROMs flash a "verification disabled" one |
| `up_param` | 8 MB partition: a GNU tar of the bootloader's JPEGs (`logo.jpg` is the first screen) |
| `/data/apex/active` | Updated core Android modules from Play system updates |

Read the bootloader revision without Settings: in TWRP > Advanced > Terminal (or `adb shell`)
run `getprop ro.boot.bootloader`.

---

## Final working recipe (short version)

1. Odin, AP = **ExtremeROM TWRP** (`ExtremeROM_Nexus_G973_TWRP_OdinPack_v2.tar`), then boot straight into TWRP.
2. Make `/data` **ext4** (YuROM refuses f2fs), wipe it.
3. Put the 3 `DATA_xof3.zip` files and the **patched** installer in the same folder on the phone.
4. Run the installer (TWRP Install, or over adb, see below). Wait for "readback passed" and "hotfix r7 installed".
5. Reboot. **The first boot restarts 5-6 times before setup. Wait.** Later boots are normal.

---

## Wall 1: the official TWRP (twrp.me) bootloops

**Symptom:** Samsung logo > TWRP splash > the phone turns off, in a loop. ExtremeROM's TWRP works fine.

**Not the cause:** vbmeta. If vbmeta were wrong, the bootloader would refuse before TWRP ("only official
released binaries"). Seeing the TWRP splash means the recovery kernel booted and TWRP itself crashed.
The `vbmeta.tar` from twrp.me was already "verification disabled" (flags byte at offset 120 = `2`):

```bash
tar -xf vbmeta.tar && xxd -s 120 -l 4 vbmeta.img   # 0000 0002 = verification disabled
```

**Cause:** official TWRP 3.7.0_9-1 (Feb 2023) does not cope with this device after ExtremeROM
(repartitioned, f2fs data, newer boot pieces). **Fix:** use the ROM community's own TWRP
(ExtremeXT TWRP 3.7.1_12). Do not burn hours on the official one.

## Wall 2: "The compatible recovery BusyBox is required"

**Symptom:** the YuROM installer aborts with `The compatible recovery BusyBox is required. Updater process ended with ERROR: 1`.

**Cause:** the first line of the installer's `update-binary` is `[ -x /sbin/busybox ] || abort ...`.
Official TWRP has `/sbin/busybox`. ExtremeXT TWRP has **no busybox at all**, but has every tool the
installer uses (`unzip` via ziptool, `sha256sum`/`dd`/`mktemp` via toybox, `awk`, `sh`).

How to check what a recovery image ships without flashing it: the ramdisk is LZMA (`]\x00\x00\x80`)
or lz4; unpack it and list the cpio entries (a short Python script did this, `lzma.FORMAT_ALONE`).

**Fix:** patch only `META-INF/com/google/android/update-binary` so it falls back to the plain commands:

```sh
BB=; [ -x /sbin/busybox ] && BB=/sbin/busybox
for t in sh unzip sha256sum; do [ -n "$BB" ] || command -v $t >/dev/null 2>&1 || abort "Recovery is missing $t."; done
$BB unzip -p "$SELF" artisan/install.sh > "$WORK/install.sh" || abort '...'
actual="$($BB sha256sum "$WORK/install.sh")" || abort '...'
$BB sh "$WORK/install.sh" "${1:-3}" "$OUTFD" "$SELF"
```

The installer verifies the hash of `install.sh` (left untouched) and of the DATA zips, not of
`update-binary`, and TWRP does not check zip signatures by default, so the patched zip installs.
Check the DATA zips on the PC first with `sha256sum`. The expected hashes are inside `install.sh`.

## Wall 3: "failed to unmount /vendor" and the real error behind it

**Symptom:** `failed to unmount /vendor (Device or resource busy)` then error 1.

**Not the cause:** /vendor. That is TWRP noise, and nothing held it (checked over adb:
`/proc/mounts`, `/proc/*/maps`). **Cause:** `/data` was **f2fs** (ExtremeROM's format) and the
installer requires **ext4**:

```sh
awk -v data=/data '$2 == data && $3 == "ext4" { found=1 } END { exit !found }' /proc/mounts || abort '...ext4 /data...'
```

TWRP "Format Data" keeps the current filesystem. Use **Wipe > Advanced Wipe > Data > Repair or
Change File System > Change File System > EXT4**, or over adb from TWRP (`sda34` = userdata here):

```sh
umount /sdcard; umount /data; grep sda34 /proc/mounts     # must print nothing
mke2fs -F -t ext4 -b 4096 /dev/block/sda34
e2fsdroid -e -S /file_contexts -a /data /dev/block/sda34
mount -t ext4 /dev/block/sda34 /data
mkdir -p /data/media/0 && chown -R 1023:1023 /data/media && chmod 770 /data/media /data/media/0
chcon -R u:object_r:media_rw_data_file:s0 /data/media
```

Only `lost+found` and `media` may exist in `/data` afterwards, or the installer takes the "upgrade" path
and refuses.

## Wall 4: ExtremeROM repartitioned the phone

```sh
for p in vbmeta system vendor dtb dtbo boot; do echo "$p $(cat /sys/class/block/$(basename $(readlink -f /dev/block/by-name/$p))/size)"; done
```

| Partition | Stock | After ExtremeROM |
| --- | --- | --- |
| system | ~11.7M sectors | 16384000 (8000 MiB) |
| vendor | 2252800 (1100 MiB) | 3072000 (1500 MiB) |

YuROM's `install.sh` accepts system/vendor **at least** the minimum (fine). But every hotfix part inside
`artisan/hotfix-r7.zip` (Hotfix_r7, Bluetooth_Fix_r2, SyncTile_Fix_r1, the S10e ones) checks
`[ "$sectors" = "$SECTORS" ]` = exact stock size, and would refuse. Without the hotfix: dropped calls,
wrong resolution, Chrome restarting the phone.

**Fix:** change the check to `-ge` in each part, then rebuild the hash chain bottom-up:
1. patched part zip > new sha256 > replace the old hash in the bundle's `update-binary` (`PARTS=` list)
2. repacked `hotfix-r7.zip` > new sha256 > replace `CALL_FIX_SHA256=` in the installer's `update-binary`
3. verify the whole chain in a script before using it (each hash matches the bytes it names).

Saved as `YuROM_R34_G973F_INSTALLER_ExtremeTWRP_v2.zip` (busybox fallback + size fix). The alternative
is to flash full stock firmware with `CSC_` (not `HOME_CSC`), which restores stock partition sizes.

## Installing over adb from TWRP (no tapping, full log)

```bash
export MSYS_NO_PATHCONV=1      # Git Bash: stop it rewriting /data/... into C:/Program Files/Git/data/...
adb push DATA_1of3.zip DATA_2of3.zip DATA_3of3.zip INSTALLER_v2.zip /data/media/0/
adb shell 'Z=/data/media/0/INSTALLER_v2.zip; unzip -p $Z META-INF/com/google/android/update-binary > /tmp/ub;
  (sh /tmp/ub 3 1 $Z; echo "EXIT=$?") > /tmp/install.log 2>&1 </dev/null &'
```

- `3 1 zip` = API version, output fd 1, zip path, the same arguments TWRP passes.
- The log gets partly overwritten (the script reopens `/proc/self/fd/1`), so read it with
  `cat /tmp/install.log | tr '\0' '\n'`. The last lines plus `EXIT=0` are what matter.
- In a `while read` loop, use `adb shell -n` or adb eats the loop's input.

Verify what was written against the ROM's own manifest (`artisan/chunks.tsv`):

```bash
grep -E "^(boot|dtb|dtbo|vbmeta)\b" chunks.tsv | while read part off bytes sha entry; do
  got=$(adb shell -n "head -c $bytes /dev/block/by-name/$part | sha256sum" </dev/null | cut -d' ' -f1)
  [ "$got" = "$sha" ] && echo "$part OK" || echo "$part MISMATCH"; done
```

## First boot: 5-6 restarts is normal (for this build)

Samsung logo > "powered by Android" > animation > black > again, 5-6 times, then setup appears.
It is not a bootloop. Every restart showed up as Windows' USB "connect" sound on the laptop, so that
sound is a way to count them. Afterwards:

```bash
adb shell getprop persist.sys.boot.reason.history   # "reboot,..." = requested restarts, not crashes
adb shell dumpsys dropbox | grep -E "^[0-9]{4}-"     # crash entries; *_KP = kernel panic
```

One of them was a panic forced from userspace (`sysrq_handle_crash <- write_sysrq_trigger`), i.e. a
first-boot step deliberately resetting. A second boot is one clean boot.

**Debugging a phone that loops before the "Allow USB debugging" prompt:** the Android logs are
FBE-encrypted and TWRP could not decrypt them. `/proc/last_kmsg` after a *forced* restart is a cold
boot and only has the bootloader log. Changing `ro.adb.secure=0` in `/vendor/build.prop` did **not**
work on this user build (still "unauthorized"). If needed again: copy the PC's `adbkey.pub` into
`/data/misc/adb/adb_keys` from an init `.rc` on vendor, or just wait, since here it was the normal first boot.

## Magisk

YuROM ships Magisk. Open the stub app > "upgrade to full Magisk" > reboot. The **Install** button on
Magisk's home screen is always there (re-patch/update). It does not mean it is not installed. Root for adb:
run `adb shell su -c id` and tap Grant for "Shell". Use `su -mm -c` to remount `/vendor` rw.

## Custom first screen ("bloodykheeng" logo)

The first screen (SAMSUNG Galaxy, Secured by Knox) is `logo.jpg` inside `up_param`
(1440x3120, baseline JPEG). Replace it, keep everything else byte for byte:

```bash
adb shell su -c 'dd if=/dev/block/by-name/up_param of=/data/local/tmp/up_param.img'   # back up first!
adb pull /data/local/tmp/up_param.img
```

1. Make a 1440x3120 JPEG (PIL, Montserrat Black, red gradient + glow), `progressive=False`, `subsampling=2`.
2. Rebuild the tar with Python `tarfile`, **same format (gnu), same member order and metadata**, only
   `logo.jpg` swapped, padded with zeros to exactly 8388608 bytes. Check every other member is identical.
3. Write it and verify:
   ```bash
   adb push up_param_new.img /data/local/tmp/
   adb shell su -c 'dd if=/data/local/tmp/up_param_new.img of=/dev/block/by-name/up_param bs=4096 conv=fsync; sha256sum /dev/block/by-name/up_param'
   ```
Restore = the same `dd` with the backup. A missing or bad image only makes the bootloader skip it
(it already logs `find fail!(booting_warning.jpg)` and carries on).

## Boot animation: why it is drawn too big, and why we left it

The animation after the logo is Samsung's own `bootsamsung.qmg` + `bootsamsungloop.qmg`
(`shutdown.qmg` for power off). The bootanimation binary links only `libQmageDecoder`, so **QMG only**,
no `bootanimation.zip`. There is no public QMG encoder. Samsung converts PNGs for Knox business
customers.

Re-checked 2026-12-04, for an own animated logo (like the laptop's sign-in intro in
[../windows/custom-boot-logo-hackbgrt.md](../windows/custom-boot-logo-hackbgrt.md)). `strings /system/bin/bootanimation`
lists only `*.qmg` names (`bootsamsung`, `bootsamsungloop`, `bootsamsungcarrier`, `fota_*`, `sub_*`) and search paths
(`/system/media/`, `/prism/media/carriers/`, `/omr/res/media/`). Still no `bootanimation.zip`. Still no public
encoder. Magisk projects like [John0n1/SMbootFX](https://github.com/John0n1/SMbootFX) only swap in ready-made QMG
files, and Knox says to send Samsung PNGs. The only other routes are writing a Qmage encoder ourselves, or putting an
AOSP `bootanimation` binary over Samsung's (it would have to work with this port's SurfaceFlinger). So the phone keeps
the **still** custom logo in `up_param` (above), and the user is fine with that.

The log explains the bad scaling (the ROM is ported from a 1080x2340 Galaxy):

```bash
adb shell logcat -d | grep '!@BootAnimation' | grep -E 'resolution|Load'
#  <<MAIN>> RESOURCE resolution w = 1080, h = 2340
#  DEVICE DISPLAY resolution w = 1440, h = 3040
```

Overlaying the loop with the main file via a Magisk module made it worse (MAIN is the "Samsung Galaxy"
part and is mis-scaled too), so it was reverted. Hiding the animation was rejected, because a black screen looks like a crash.

**Fixed by the dev's BootLogo Fix r1** (release `v35-r34-fixes1` on github.com/yuefdev/YuROM-Ultra). It puts
QHD (1440x3120) boot/loop/shutdown QMGs **and the bootanimation binary from a QHD One UI 9 phone** in
`/vendor/etc/s10-bootlogo/`, and bind-mounts them over `/system/media` and `/system/bin/bootanimation` at
`post-fs` (`/vendor/etc/init/10-s10-bootlogo.rc`, plus one odm_sepolicy rule `allow init bootanim_exec (file (mounton))`).
A watcher restarts the animation once after the switch to FHD+. Known: the logo plays twice.
It has the same exact vendor-size check, so on the repartitioned phone: copy the zip, change line 98
`[ "$sectors" = "$SECTORS" ]` to `[ "$sectors" -ge "$SECTORS" ] 2>/dev/null`, and rebuild the zip with **fresh
ZipInfo headers** (reusing the original ZipInfo objects gave "Bad magic number for file header" on read-back).
Verify with Python plus `unzip -t`, then run it in TWRP over adb:
```bash
adb reboot recovery; adb push fix.zip /tmp/bootlogo.zip
adb shell 'unzip -p /tmp/bootlogo.zip META-INF/com/google/android/update-binary > /tmp/ub; sh /tmp/ub 3 1 /tmp/bootlogo.zip; echo EXIT=$?'
```
Result: `RESOURCE resolution w = 1440, h = 3120` on both runs (1440x3040 then 1080x2280), centred, no denials.
(TWRP's toybox `grep` does not understand `\|`, so use `grep -E 'a|b'`.)

## Bootloop after the battery dies: the APEX guard module

On ExtremeROM, if the battery died with an app open, the next boot looped on the Samsung logo and the
only fix was TWRP > delete the contents of `/data/apex/active`. Cause: a half-written Play system update
(APEX) and no checkpoint/rollback on this device.

Magisk module `apex_bootloop_guard` (`D:\OS\S10 custom rom\4_modules\magisk_modules\`):

`post-fs-data.sh` (every boot, early):
```sh
D=/data/adb/apexguard; LIMIT=3; mkdir -p "$D"
C=$(cat "$D/count" 2>/dev/null); case "$C" in ''|*[!0-9]*) C=0 ;; esac
C=$((C + 1)); echo "$C" > "$D/count"; echo "$(date '+%F %T') boot attempt $C" >> "$D/log.txt"
if [ "$C" -ge "$LIMIT" ]; then
    if [ -n "$(ls -A /data/apex/active 2>/dev/null)" ]; then
        rm -rf "$D/quarantine"; mkdir -p "$D/quarantine"
        mv /data/apex/active/* "$D/quarantine/" && echo "$(date '+%F %T') BOOTLOOP: moved apex/active" >> "$D/log.txt"
    fi
    echo 0 > "$D/count"
fi
```
`service.sh` (boot finished and stayed up 60 s = good boot):
```sh
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 5; done
sleep 60; echo 0 > /data/adb/apexguard/count
```
Install: `adb push apex_bootloop_guard.zip /data/local/tmp/ && adb shell su -c 'magisk --install-module /data/local/tmp/apex_bootloop_guard.zip'`, reboot,
then `su -c cat /data/adb/apexguard/log.txt` shows `boot attempt 1` ... `boot OK`.
Remove a module: `su -c touch /data/adb/modules/<id>/remove` and reboot.

## No region (CSC/OMC) loaded: call recording missing (fixed)

**Symptom:** no call recording (ExtremeROM had it), `getprop ro.csc.sales_code` empty, `/optics` and
`/prism` are empty folders, `SemCscFeature: files does not exist from null` in logcat.

**Cause:** YuROM never mounts the `optics` (carrier configs) and `prism` (OMC etc) partitions. Stock mounts
them in first stage. `init.rc` has `import /prism/etc/init/init.rc`, but that runs before `/prism` exists.
The partitions still held ExtremeROM's OMC (`SAOMC_SM-G973F_OXM_SWC_15_0010`, region from
`/efs/imei/mps_code.dat` = SWC).

**Fix, part 1: mount them** from the vendor fstab (`mount_all` runs at `fs`, before init's builtin
`omc_update` at `post-fs`). Add after the efs line of `/vendor/etc/fstab.exynos9820`:
```
/dev/block/by-name/prism	/prism	ext4	ro,nosuid,nodev,noatime	wait,nofail
/dev/block/by-name/optics	/optics	ext4	ro,nosuid,nodev,noatime	wait,nofail
```
and `/vendor/etc/init/09-yurom-omc-prism.rc`:
```
on fs
    mount ext4 /dev/block/by-name/omr /omr nosuid nodev noatime noauto_da_alloc,discard,journal_checksum,data=ordered
```
- `nofail` = a mount failure never stops boot.
- **`/vendor/etc` is a read-only overlayfs** (vendor_overlay), so `remount,rw /vendor` is not enough. Write
  through a second mount of the block device:
  ```sh
  su -mm -c 'mount -o remount,rw /vendor; mkdir -p /mnt/vrw; mount -t ext4 -o rw /dev/block/by-name/vendor /mnt/vrw
  cat /data/local/tmp/fstab.exynos9820 > /mnt/vrw/etc/fstab.exynos9820     # cat > keeps inode + SELinux label
  umount /mnt/vrw; mount -o remount,ro /vendor'
  ```
  New files under `/vendor/etc/init` need `chcon u:object_r:vendor_configs_file:s0`.
- `setprop ro.omc.*` / `chown` in a vendor `.rc` are refused: vendor rc runs as **vendor_init**, which may not
  set `csc_prop` (`avc: denied { set } ... vendor_init ... csc_prop`).

**Fix, part 2: set the props from Magisk.** After part 1, `omc_update` logs `SALES_CODE : SWC` and
`OMC_PATH : /optics/configs/carriers/single/SWC/conf`, but the props stay empty. Module `omc_region_fix`,
`post-fs-data.sh` (runs before zygote) with `resetprop -n`:
```sh
CODE=$(cat /efs/imei/mps_code.dat | tr -d '[:space:]'); CONF=/optics/configs/carriers/single/$CODE/conf
resetprop -n ro.csc.sales_code $CODE;      resetprop -n ro.csc.country_code SWITZERLAND
resetprop -n ro.csc.countryiso_code CH;    resetprop -n ril.sales_code $CODE
resetprop -n mdc.sys.omc_salescode $CODE;  resetprop -n persist.sys.omc_path $CONF
resetprop -n persist.sys.omc_etcpath /prism/etc/carriers/single/$CODE
resetprop -n mdc.system.path $CONF/system  # <- the one SemCscFeature needs ("from null" before it)
resetprop -n mdc.system.nw_path $CONF/system; resetprop -n mdc.matched_code $CODE
resetprop -n persist.omc.sales_code $CODE; resetprop -n ro.omc.multi_csc OXM   # (+ the rest in the module)
```
Do **not** set `ro.omc.changetype DATA_RESET_ON` / `ro.simbased.changetype`: with a foreign SIM the phone
could switch CSC and **factory reset itself**. Result: `SemCscFeature: Encoded`, and call recording is back.

**How the property names were found:** pull `/system/framework/framework.jar`, scan its `classes*.dex` for
printable strings with Python (`re.finditer(rb'[\x20-\x7e]{4,160}', dex)`), grep `mdc\.|persist\.sys\.omc|ro\.csc`.

### Reading Samsung's encrypted `cscfeature.xml`
OMC text files (`cscfeature.xml`, `customer_carrier_feature.json`) are encoded. Algorithm from
fei-ke/OmcTextDecoder ("decompiled from csc.apk"): **decode** = for each byte i, rotate left by
`SHIFTS[i % 256]`, XOR with `SALTS[i % 256]`, then **gunzip**. **Encode** = gzip(level 9), XOR salt, rotate right.
The Python port with both 256-entry tables is in `D:\OS\S10 custom rom\3_fixes\omc_fix\omc_codec.py`
(`python -I omc_codec.py decode cscfeature.xml out.xml`). Gzip's CRC proves the tables are right.
The decoded SWC file showed ExtremeROM's edit:
```xml
<!-- Added by unica/mods/csc/customize.sh -->
<CscFeature_VoiceCall_ConfigRecording>RecordingAllowed</CscFeature_VoiceCall_ConfigRecording>
```

## Quick panel Mobile data tile does nothing (ROM telephony bug, not fixed)

Tap is registered (`SystemUIAnalytics ... MobileData, icon tap`), nothing else happens. The chain:
1. SystemUI `MobileDataTileUserActionInteractor.handleClick` starts with
   `mobileConnectionsRepository.getActiveMobileDataRepository()`; null means a silent return.
   `dumpsys activity service com.android.systemui/.SystemUIService` shows `Current active data subId=-1`.
2. `dumpsys telephony.registry`: `mActiveDataSubId=-1`. `dumpsys isub`: `activeDataSubId=1`.
3. `dumpsys activity service com.android.phone/com.android.phone.TelephonyDebugService` (PhoneSwitcher section):
   `DDS change success, PhoneId : 0` then `notifyPreferredDataSubIdChanged to -1`, `mPreferredDataSubId=-1`.
   Samsung's `PhoneSwitcherForMultiSim` maps phone 0 to subId -1 when publishing (single SIM in a DSDS model).
   An airplane-mode cycle does not fix it.
**Fixed with a root workaround** (Magisk module `data_tile_fix`): tell the registry the real value through the
same binder call the phone service should make. On this build `ITelephonyRegistry.notifyActiveDataSubIdChanged`
is transaction **30** (read from `TRANSACTION_notifyActiveDataSubIdChanged` in framework.jar's dex static values):
```sh
su -c 'service call telephony.registry 30 i32 1'   # 1 = settings get global multi_sim_data_call
dumpsys telephony.registry | grep mActiveDataSubId  # -> 1, SystemUI: "Current active data subId=1", tile works
```
`service.sh` waits for boot_completed, **only runs if `ro.build.display.id` equals the tested build** (transaction
numbers change between builds), then every 30 s re-publishes `multi_sim_data_call` whenever the registry
disagrees (airplane mode makes PhoneSwitcher publish -1 again). It gives up after 3 failed sets.
Log: `/data/adb/data_tile_fix.log` (`active data sub -1 -> 1` after each boot).

**Reading compiled code without a decompiler** (jadx download was blocked): a ~100-line Python dex walker that,
per method of a class, lists `invoke-*` targets, field refs and `const-string`s (instruction widths by opcode,
skipping switch/array payloads). That was enough to see the null-check-and-return in `handleClick`.
Script: `dexcalls.py` (kept with the S10 files).

### Tile "slow to turn on" with Wi-Fi off: a 5 s system_server freeze (fixed 2026-11-19)

Symptom: Wi-Fi on, the data tile toggles instantly. Wi-Fi off: **off** is instant, **on** takes 3-5 s before the
tile colours up. Measuring first (don't guess):
- Tapping with `input tap` and timing: tile state changed in ~0.1 s, data connected in ~0.4 s. So telephony was fine.
- The user's own taps with `logcat -c` before: SystemUI's log (`Tile.MobileDataTile ... state=2`) was also fast,
  **but** right before every "on" tap: `W/Looper (system_server): Slow dispatch took 5015ms main ...
  LoadedApk$ReceiverDispatcher` and `Slow delivery took 4426ms android.ui ... GestureDetector`. The tap itself
  sat in a queue for 5 s. The freeze always started right after the "off" (= no network at all, since Wi-Fi was off).
- Stack of the frozen main thread: `kill -3 <system_server pid>` writes `/data/anr/trace_00` (`debuggerd -j` from a
  Magisk shell fails: `Failed to write tombstoned output: Permission denied`, SELinux won't let system_server write
  to the su pipe). The main thread was in
  `RealTimeTokenService$2.onReceive` -> JNI `RealTimeTokenManager::getActiveTokenNumber` (`librtts_client.so`) ->
  `AServiceManager_getService` -> `usleep` loop.
- `RealTimeTokenService` (Samsung, `services.jar`) listens to `CONNECTIVITY_CHANGE`, `BOOT_COMPLETED`, `TIME_SET`;
  when the active network is not connected it asks the HAL
  `vendor.samsung.hardware.security.rtts.ISehRealTimeToken/default` for the token count. The S10 vendor has no such
  HAL (same class of problem as the missing `ISehEngmode`), and libbinder's `getService` polls 5 s before returning
  NULL, on system_server's main thread. SystemServer starts it with a hard-coded check (`"36"` >= 34), no prop to turn
  it off; patching services.jar risks a bootloop.

**Fix: Magisk module `rtts_stub`.** A 6 KB NDK program (`rtts_stub_src/rtts_stub.c`) that `dlopen`s
`libbinder_ndk.so`, defines a class with descriptor `vendor.samsung.hardware.security.rtts.ISehRealTimeToken`,
`AServiceManager_addService(binder, ".../default")`, `ABinderProcess_joinThreadPool()`, and answers every
transaction with `UNKNOWN_TRANSACTION`. The lookup is now instant; the client logs
`getActiveTokenNumber error[0]` after ~1 ms (it failed before too, just 5 s later). No "Slow dispatch" any more.
- `AServiceManager_addService` / `ABinderProcess_*` are not in the NDK stubs: get them with `dlsym`.
- servicemanager only demands a VINTF manifest entry for binders with VINTF stability; a plain local binder can be
  registered under a HAL-style name.
- `sepolicy.rule`: `allow system_server magisk binder { call transfer }`, `allow system_server default_android_service
  service_manager find`, `allow servicemanager magisk binder { call transfer }` (+ dir/file/process getattr so it
  can read the caller). Live testing first with `magiskpolicy --live "<rules>"`.
- Built with NDK 30: `aarch64-linux-android29-clang -O2 -s -o rtts_stub rtts_stub.c -ldl`.
Same freeze hit every full network loss (airplane mode, leaving Wi-Fi with data off), not only the tile.
Also `data_tile_fix` v2: checks every 2 s for 3 min after boot (was: wait 20 s, then every 30 s), because the
PhoneSwitcher -1 bug returns at every boot and the tile ignores taps until the fix lands.

## Galaxy Store: "not compatible with your phone's operating system"

Gallery's Photo Editor, Galaxy AI language packs / voice styles, Samsung Semantic Core all fail. The ROM ships
these as **stubs** (e.g. `/system/priv-app/OfflineLanguageModel_stub/`) or not at all (Photo Editor,
Samsung TTS `com.samsung.SMT`), and the real app comes from Galaxy Store, which matches on **model + API level**.
The public update-check endpoint shows it:
```
https://vas.samsungapps.com/stub/stubUpdateCheck.as?appId=<pkg>&versionCode=0&deviceId=<model>&mcc=..&mnc=..&csc=..&sdkVer=<api>&pd=0
```
| deviceId / sdkVer | Photo Editor answer |
| --- | --- |
| SM-G973F / 37 (this phone) | resultCode 0 "Couldn't find your app which matches ... device, api level" |
| SM-S938B / 37 | resultCode 2, 3.9.09.16 |
| SM-G973F / 31 (real S10 firmware) | resultCode 2, 3.0.26.51 |

The S10 officially ended at Android 12, so "S10 + Android 17" matches nothing. The offline language model is
`resultCode 0 "Application is not approved as stub"` for every model (not delivered through the stub channel),
so the ROM has to bundle the full app. Options: the ROM bundles the apps, or an APK the user gets from a
trusted source is installed with `adb install`.

## Hide the gesture hint (bottom pill)

Settings > Display > Navigation bar has no "Gesture hint" switch. **That is stock Samsung, not a ROM bug:** Samsung removed it in One UI 6.1, and the official way is **Good Lock > NavStar**. Without Good Lock, the setting still works if SystemUI is restarted:
```sh
adb shell settings put global navigation_bar_gesture_hint 0
adb shell su -c 'kill $(pidof com.android.systemui)'   # SystemUI restarts at once and the pill is gone (persists across reboots)
```
- **Don't** switch the overlay by hand (NavStar manages those) to `com.samsung.internal.systemui.navbar.gestural_no_hint` or `sec_gestural_no_hint`:
  on this ROM the system rejects them and falls back to **three-button** (`navigation_mode=0`). Restore with
  `cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.gestural`.
- **Don't** use `pkill -f com.android.systemui` inside `adb shell '...'`: `-f` matches the shell's own command line and kills it.
- Undo: `settings put global navigation_bar_gesture_hint 1`, then restart SystemUI again.
- **The proper way (works):** Galaxy Store > Good Lock > NavStar > **Swipe gestures** (bottom) > turn on **Enable extra gesture settings** (the other options are greyed out unless Buttons is chosen, which is normal). Then Settings > Display > Navigation bar > Swipe gestures > **More options** shows the **Gesture hint** switch.
- (Retired) **On-phone toggle, no PC:** Magisk module `gesture_hint_toggle` with an `action.sh` (Magisk 28+ shows an
  **Action (▶) button** on the module in the Magisk app and runs it as root). The script flips
  `navigation_bar_gesture_hint` 0/1, prints SHOWN/HIDDEN, then `kill $(pidof com.android.systemui)`. It refuses if
  `navigation_mode` is not 2. Tip: after `magisk --install-module`, also copy `action.sh` into
  `/data/adb/modules/<id>/` so the button works before the next reboot. **Removed:** killing SystemUI while Magisk's action screen is open left a black screen (back did nothing; power gave the lock screen). NavStar is the right tool, so don't kill SystemUI from an app UI.

## Screen goes black in sunlight (won't wake until turned face-down)

Cause: **Accidental touch protection** (`settings get system screen_off_pocket` = 1) keeps the screen off while the
proximity sensor reads "covered". Sunlight's infrared blinds the S10's `TMD4910` proximity sensor, so it reads "near".
Notifications and Bluetooth keep working; turning the phone face-down "uncovers" it. Fix: Settings > Display >
Accidental touch protection **off** (`settings put system screen_off_pocket 0`).
Note for the dev: on this port `android.sensor.proximity` (type 8) is a Samsung **"Palm Proximity Sensor"**, and the
real TMD4910 is only `com.samsung.sensor.physical_proximity`.

## Screen suddenly goes almost black while scrolling (HDR videos): fixed

Symptom: while scrolling Instagram/YouTube, the screen dims to near-black for a moment, then recovers. The
brightness slider looks unchanged (with adaptive brightness on, it shows your preference, not the live level).
Not the light sensor (`lux=52` steady). Logcat `DisplayPowerController` shows a switch each time an HDR video is on screen:
```
Animating brightness: target=498(1.95), sdrTarget=125(0.49), reason=automatic[125] -> hdr[498]
BrightnessEvent: brt=0.4896(87.0%)(hdr=1.9526), nits=198.2(hdr=976.3) ... reason=automatic [ hdr ]
```
while the panel reports `HdrCapabilities{mSupportedHdrTypes=[2, 3, 4], mMaxLuminance=400.0 ...}`. The donor's HDR
brightness targets 976 nits on a panel declaring 400, so Android dims the SDR UI to "make room" and everything goes dark.
**Fix (disable HDR output, reversible):**
```sh
adb shell settings put global are_user_disabled_hdr_formats_allowed 0
adb shell cmd display set-user-disabled-hdr-types 1 2 3 4   # DolbyVision, HDR10, HLG, HDR10+
adb shell cmd display get-user-disabled-hdr-types           # -> [1, 2, 3, 4]
# undo: cmd display set-user-disabled-hdr-types   (no args), settings delete global are_user_disabled_hdr_formats_allowed
```
Then fully restart the app. Result: 0 `-> hdr[` switches in 40 s of scrolling reels (several before).
(`settings put global user_disabled_hdr_formats` alone did nothing live. Use the `cmd display` command.)

**That only covers HDR *video*.** Instagram reels kept triggering `-> hdr[501]` (Ultra HDR / extended-brightness
content is not an HDR video type). Also `cmd display set-hdr-conversion-mode 3 -1` (force SDR) does nothing on the
built-in panel. **Real fix: a static RRO overlay** (Magisk module `hdr_dimming_fix`) that makes the HDR nits equal the
SDR nits. The ratio becomes 1x, so there is nothing to dim:
- read the donor map: `cmd overlay lookup android android:array/config_sdrHdrMapSdrNits` (502 values: 1..500, 1500,
  2500) and `...config_sdrHdrMapHdrNits` (199 -> 199.282 ... -> 1500)
- overlay `res/values/arrays.xml`: `<array name="config_sdrHdrMapHdrNits">` = the SDR list
- manifest `<overlay android:targetPackage="android" android:isStatic="true" android:priority="999"/>`
- build with the Android SDK on the PC: `aapt2 compile --dir res -o res.zip`, `aapt2 link -I platforms/android-36/android.jar
  --manifest AndroidManifest.xml -o unsigned.apk res.zip`, `zipalign -p 4`, `apksigner sign` (own keystore via keytool)
- Magisk module path `system/product/overlay/S10HdrFix/S10HdrFix.apk` (preinstalled = may overlay private
  framework resources). Reboot, then check with `cmd overlay lookup ... | sed -n 199p` -> `199.0`.
Confirmed: both reels that went dark stay normal, and `hbmMode=off` while Instagram plays them.
(`cmd overlay fabricate` from the shell says "must be root", and it can't do arrays anyway.)

## Screen goes dark in direct sun (sunlight HBM drives the panel out of range)

What the user saw with the brightness bar open in the sun: the bar **climbs, then the screen suddenly goes dark**;
facing away, the screen lights up again **as the bar comes back down**. So the dark state lines up with the
**top of the range**, the sunlight HBM above 1.0, and not with low brightness.
Numbers: forced `cmd display set-brightness 1.0` gives `/sys/class/backlight/panel/brightness` 25500,
`actual_brightness` 420 (fine). Driver `max_brightness` = 48600. The donor's curve goes to 2450 nits
(`config_screenBrightnessNits`, backlight up to 1275), far past what the S10 driver takes, so in HBM the panel
goes dark instead of brighter. (At lux 1435 behind a privacy guard HBM did not start; in strong sun it does.)
**First attempt was wrong:** lowering `config_autoBrightnessHbmAmbientLux` to 1000 made HBM start *more* often.
**Fix:** HBM effectively off in the same RRO, `<integer name="config_autoBrightnessHbmAmbientLux">100000</integer>`
(-> `mHbmData=HBM{minLux: 100000.0`). Max is then 1.0 (~420 nits): not dazzling, but never black.
**Verified in the sun (2026-11-18):** the bar rises to max and stays readable, with no blackout, and eases down facing away. One UI "Extra brightness" (`secure screen_extra_brightness`) made no difference.

## Bluetooth pairings deleted at every reboot: FIXED (Samsung root check in libbluetooth_jni)

Symptom: after a reboot the headset (dual-connection oraimo) never auto-connects and must be paired again.
`dumpsys bluetooth_manager` shows `Bonded devices: 0`, `bredr_linkkey_known:F`, and the boot log has
`bt_btif_storage: btif_in_fetch_bonded_devices: enc key isn't available. remove device` + `bt_paired_device_deleted`.
What it is not: a startup race (Bluetooth kept off until after PIN unlock still deleted the bond), and not Common
Criteria (`BluetoothKeystoreService: init isCommonCriteriaMode: false`). Also don't touch `security.mdf`
(`vold` reads it). What it is: on **rooted/modified Samsung** builds, the native library stores the LinkKey with its
own encryption (15-char placeholder in bt_config.conf) and refuses to restore it, the known "rooted Samsung loses BT
pairings" problem. **Credit:** the fix comes from the Magisk module [3arthur6/BluetoothLibraryPatcher](https://github.com/3arthur6/BluetoothLibraryPatcher) (`hexpatch.sh` holds the per-API hex patterns), found through the XDA thread [Bluetooth pairing lost after every reboot](https://xdaforums.com/t/bluetooth-pairing-lost-after-every-reboot.3682172/) (post #14 by UniX1803 links the module). The module itself refuses Android 17 (no API 37 entry) and patches the APEX copy, while YuROM uses a vendor bind-mounted copy, so we applied its API 36 pattern by hand.
The patcher has no Android 17 entry, but its **API 36 pattern matches YuROM's lib exactly once**:
```
libbluetooth_jni.so  pre : 00122a0140395f01086b00020054   (cmp w10,w8 ; b.eq)
                     post: 00122a0140395f01086bde030014   (cmp w10,w8 ; b  -> skip the check)
```
YuROM uses `/vendor/lib64/s10-r8/libbluetooth_jni.so`, bind-mounted over the APEX copy by Bluetooth_Fix r2. So patch
that file in place: back it up, change exactly one aligned instruction (3 bytes at 0x7abae8), and write it through a
second vendor mount (`cat >` keeps the inode and the `system_lib_file` label). Bluetooth must be off while writing. Reboot.
Result: pair once, reboot, `Bonded devices: 1`, and no `enc key isn't available` in the log.
Undo: write back `/data/adb/bt_patch_backup/libbluetooth_jni.ORIGINAL.so` (sha 5a1ee6c3…; patched e4180f32…).

## Face recognition, and the 5 s lag before "Confirm PIN"

Face unlock does not work on R34. The dev said on XDA (post #687) that "a major update is coming very soon + Face ID".

**The PIN-screen lag is not face unlock (root cause found):** `ConfirmLockPassword` took **5.66 s** to show
(`performCreate,5056`). In onCreate, Samsung's `EngineeringModeManager` loads `lib.engmodejni.samsung.so`, which
asks for the AIDL HAL `vendor.samsung.hardware.security.engmode.ISehEngmode/default`. It does not exist on the
S10 vendor, so libbinder logs `Waiting for service ...` and gives up after its fixed **5 s** getService poll
(`didn't start. Returning NULL`). It happens on every screen that asks for the PIN first.
How it was measured:
```sh
adb shell 'logcat -d -b main,system,events -v threadtime -t 20000' | grep -E "START u0.*ConfirmLock|wm_on_create_called.*ConfirmLock|Displayed .*ConfirmLock"
# then read that PID's main-thread lines between START and onCreate
```
`am start -W -a android.app.action.CONFIRM_DEVICE_CREDENTIAL` only times the trampoline (70 ms). Look at the real
`ConfirmLockPassword$InternalActivity` launch time instead. No safe local fix: the framework picks the slow JNI path
whenever the library *loads*, and its fallback ("em library is disabled, will use service") needs the library gone,
which risks uncaught UnsatisfiedLinkError crashes. Reported to the dev.

## Firmware APKs: "App not installed" = INSTALL_FAILED_REJECTED_BY_BUILDTYPE (fixed for Photo Editor)

The Photo Editor APK from a mirror site (`samsung-photo-editor-3-8-11-30.apk`) failed with "App not installed". `pm install` from
`/data/local/tmp` (system_server can't read `/sdcard` files: "no access to read file context fuse") gives the real error:
```
Failure [-3001: INSTALL_FAILED_REJECTED_BY_BUILDTYPE]
```
Searching services.jar for the constant -3001 (`const/16 vX, #-3001`) finds a single method:
`com.android.server.asks.ASKSManagerService.verifyASKStokenForPackage`. ASKS is Samsung's app-security check. The APK has
`SEC-INF/buildinfo.xml` with `<APKNAME name="PhotoEditor_AIFull.apk"/>` and `<KEYTYPE name="platform"/>`: it is a firmware
system app signed with Samsung's **platform key**, and ASKS will not let that be installed as a user app.

Check whether the key matches the ROM:
```bash
apksigner verify --print-certs PhotoEditor.apk | grep -m1 SHA-256
adb pull /system/framework/framework-res.apk && apksigner verify --print-certs framework-res.apk | grep -m1 SHA-256
# both 34df0e7a... on YuROM (it is built from Samsung firmware, so it keeps Samsung's platform key)
```
Same key, so the APK works as a **system app** through a Magisk module:
```
photo_editor_system/
  module.prop
  system/app/PhotoEditor_AIFull/PhotoEditor_AIFull.apk
  system/app/PhotoEditor_AIFull/lib/arm64/*.so     # the 72 lib/arm64-v8a libs extracted (extractNativeLibs=true)
```
- `/system/app`, not `priv-app`: `ro.control_privapp_permissions=enforce`, and a priv-app with privileged permissions missing
  from a `privapp-permissions-*.xml` allowlist can stop the phone from booting. Platform-signed apps get signature permissions anyway.
- Check its `uses-library` entries exist (`saiv` -> `/system/etc/permissions/saiv.xml`) and `minSdkVersion` (35).
- Result: Gallery > Edit asks for access once, then the full Photo Editor opens. It has no launcher icon (same on stock).

After installing system apps this way, grant their runtime permissions with root (`pm grant <pkg> <perm>` for each requested
permission) so their first-run permission screens do not appear. One boot-time system ANR seen right after installing
several apps: `Broadcast of Intent { act=com.sec.intent.action.SARDEVICE_CP ... MotionRecognitionSAR }` timed out 10.7 s,
58 s after boot (system busy with first-boot package work); a one-off, main thread idle when dumped.

**priv-app vs app:** if the ROM still ships `/system/etc/permissions/privapp-permissions-<pkg>.xml` for a removed app, put the app
back in `/system/priv-app` (where stock had it). A newer APK may request privileged permissions the old allowlist lacks, and with
`ro.control_privapp_permissions=enforce` that stops boot, so the module also ships `privapp-permissions-<pkg>-module.xml` listing
every permission the APK requests (`aapt2 dump permissions`; listing non-privileged ones is harmless). `make_sysapp_module.py ... priv`
does this. Downloading: APKMirror family page -> highest version -> variant page -> `download/?key=` -> `download.php?id=`, with a
browser User-Agent and the previous page as Referer (curl). Search: `/?post_type=app_release&searchtype=app&s=<name>`. Always check
package name, targetSdk and the 34df0e7a cert: the "Digital Wellbeing" there is an old `com.samsung.android.wellbeing` with another key.

APKMirror also hosts several of these Samsung system apps, signed with the same platform key. APKMirror checks signatures, and
a matching `34df0e7a...` proves the file came from Samsung, since only Samsung holds that key. Done the same way (Magisk, `/system/app`):

| App | Package | Result |
| --- | --- | --- |
| Photo Editor 3.8.11.30 | `com.sec.android.mimage.photoretouching` | works (Gallery > Edit) |
| Samsung TTS 3.5.02.31 (voice styles) | `com.samsung.SMT` (`sharedUserId=android.uid.system`) | loads, becomes default TTS |
| Semantic Core 6.0.50.22 (636 MB) | `com.samsung.android.ssco` | loads |
| Intelligence Voice Services 1.3.10.24 | `com.samsung.android.intellivoiceservice` | **fills Settings > Language packs** (see below) |
| Call Services / CallAssistViewer 18.5.00.154 | `com.samsung.android.callassistant` | **opens Text call / Live translate transcripts** from call history |
| Smart View 8.2.28.6 | `com.samsung.android.smartmirroring` | /system/app; Smart View (cast) tile available |
| Samsung Capture 6.2.12 | `com.samsung.android.app.smartcapture` | /system/app; screen recorder + screenshot toolbar (its `uses-native-library` libs are in the ROM) |
| Quick Share 13.9.10.5 | `com.samsung.android.app.sharelive` | **priv-app** (ROM still has its privapp xml; sharedUserId android.uid.sharelive) |
| Modes and Routines 5.1.03.1 | `com.samsung.android.app.routines` | **priv-app** (sharedUserId android.uid.systemui) |
| Link to Windows Service 3.6.01.2 | `com.samsung.android.mdx` | **priv-app** |
| Nearby Service 3.3.21.10 | `com.samsung.android.allshare.service.mediashare` | /system/app; **Smart View needs it**: without it the tile shows "allow Location (all the time) + Nearby devices for the Nearby Service app", and its Settings button opens `APPLICATION_DETAILS_SETTINGS` with an empty `package:` (the app is missing), so Settings closes at once. After install: grant its runtime permissions (`pm grant` each requested one, `appops set ... COARSE/FINE_LOCATION allow`), then Smart View scans for TVs. |
| Language Core 4.1.20.28 (3 GB, on-device AI language model) | `com.samsung.android.offline.languagemodel` | **impossible**: `INSTALL_FAILED_MISSING_SHARED_LIBRARY ... libenn_user_lib.so` |

`libenn_user_lib.so` is the Exynos NPU (AI chip) user library (`<uses-native-library required="true">`). The S10 vendor only has
`libenn_dsp_*`, so the Galaxy AI offline language packs cannot run here. Editing the manifest would break Samsung's signature.
The S10 does have an NPU, but its vendor uses Samsung's older **EDEN** stack (`libeden_rt.so`, `libeden_ud_npu.so`, `libnpuc_*`).
Language Core is built for the newer **ENN** stack. Everything Galaxy AI that sits on Language Core goes with it: the language packs list,
translation voice packs, Live Translate, call screening / Call assist (the call settings show Galaxy Store error **9908**).
**Correction: the empty Settings > Language packs screen was not the NPU.** Logcat while opening it:
```
ScsApi@Feature: dump(), com.samsung.android.intellivoiceservice does not exist
[LanguagePack]LanguagePackManager: LanguagePack ConfigInfo is null.
```
SecSettings builds the list from `com.samsung.android.sdk.scs.ai.asr.Environment.getLangpackConfigInfo()`, which calls the
content provider of **Samsung Intelligence Voice Services** (`get_langpack_config` -> `langpack_config_json`). YuROM leaves that
app out. Installing it (APKMirror, platform key, as `/system/app`) makes the full list appear (Arabic, Chinese, Dutch, English
AU/IN/UK/US, Filipino, ...). Installed TTS voices come from `content://com.samsung.SMT.LanguageProvider` (Samsung TTS lists the
installed `com.samsung.SMT.lang_*` voice packs). The ExtremeROM issue #462 hint ("installed TTS pack from Galaxy Store and they
started to be displayed") pointed this way. The voice pack APKs (e.g. `com.samsung.SMT.lang_en_au_m00`) are signed with a
separate Samsung store key and install as normal apps.
Each language pack is a bundle of Samsung apps fetched through the same stub API as Galaxy Store
(`vas.samsungapps.com/stub/stubUpdateCheck.as`), and the server does serve them to SM-G973F on Android 17:
on-device voice input `com.samsung.android.bixby.ondevice.<xx>`, TTS voices `com.samsung.SMT.lang_<xx>_<variant>`,
translation `com.samsung.android.nmt.apps.t2t.languagepack.en<xx>`. German is about 600 MB. If one download hangs, every later
one waits (`[processDownload] wait for task finish`); `am force-stop com.android.settings` clears the queue. The full list
(115 languages) is cached in the voice service's `shared_prefs/common:language_pack_configuration_1.xml`. Languages with no
packages (Swahili, Luganda/Ganda, Kinyarwanda, Chichewa) are hidden. After this: voice typing works, and Text call can be turned on.
Call screening still asks for Language Core and fails with 9908.

**Text call: the caller hears nothing (ROM bug, audioserver crash).** Log during a Text call:
```
SCallUI: TxAudioSynthesizerProcessor - onStart ... sampleRateInHz: 24000
SCallUI: TxAudio AudioTrackHelper - init, make AudioTrack
F/libc (audioserver): Fatal signal 11 (SIGSEGV) ... fault addr 0x90   Cause: null pointer dereference
  #00 libaudiopolicymanagerdefault.so android::AudioPolicyManager::getOutputForAttrInt(...)
  #04 audioserver android::AudioFlinger::createTrack(...)
```
Same on the earpiece without Bluetooth (5 crashes in one call), so it is not a Bluetooth issue. Every typed reply makes audioserver crash and restart (one tombstone each in `/data/tombstones`), so the reply is never
injected into the call and the call-audio capture for transcription breaks too. The S25-based audio policy code and the
S10 vendor `audio_policy_configuration.xml` (which does declare `incall_music_uplink -> Telephony Tx`) do not fit for this
track. Reported to the dev.

Root cause, traced to the instruction:
- InCallUI plays the reply with `AudioAttributes` usage `VOICE_COMMUNICATION` (2), content `SPEECH` (1) and the
  Samsung tag `VOICE_TX` (found by searching the APK's dex for the log string `init, make AudioTrack`).
- In `libaudiopolicymanagerdefault.so` (llvm-objdump from the NDK) the Samsung branch ORs
  `AUDIO_OUTPUT_FLAG_INCALL_MUSIC` (0x10000) and calls `mAvailableOutputDevices.getDevice(AUDIO_DEVICE_OUT_TELEPHONY_TX)`,
  then reads `[x22,#0x90]` without a null check. That is the `fault addr 0x90`.
- The config audioserver loads (`dumpsys media.audio_policy` -> `Config source: /vendor/etc/audio_policy_configuration_sec.xml`)
  has no Telephony Tx.
- Adding Telephony Tx + an `incall_music_uplink` mixPort with a Magisk overlay makes the policy try it, but the S10
  HAL answers `adev_open_output_stream: requested to open un-supported output ... error(-22)`. It only has
  primary / deep buffer / fast / offload / mmap / aux / multichannel playback streams. So playing audio into the call
  uplink is impossible on the S10's audio HAL. The ROM should hide Text call or null-check that lookup; keep it off.

Stopping the crash (the uplink still can't work). The branch is guarded by a tag compare:
```
7a2b4: bl   strcmp            ; strcmp(attr.tags, "VOICE_TX")   string at 0x202d1
7a2b8: cbnz w0, 0x7a418       ; not VOICE_TX -> normal path
       ...                    ; VOICE_TX -> CallAudioManager / TELEPHONY_TX branch -> null deref
```
Patch one instruction so every track takes the normal path: file offset 0x7a2b8 (vaddr == offset in this lib),
`00 0b 00 35` (cbnz) -> `58 00 00 14` (`b 0x7a418`, imm26 = (0x7a418-0x7a2b8)/4 = 0x58). Shipped as a Magisk module replacing
`/system/lib64/libaudiopolicymanagerdefault.so` with `set_perm ... u:object_r:system_lib_file:s0` in customize.sh.
Why the other side then hears **nothing at all** (not even your real voice): in Text call and Live translate,
Samsung mutes your microphone on purpose, so only the synthesized voice goes up, and that voice can't be sent on the S10.
Live translate settings live in `Settings.System` (keys found as strings in InCallUI's dex):
```bash
adb shell settings put system translate_during_calls_mute_my_voice 0      # the other side hears your real voice
adb shell settings put system translate_during_calls_mute_other_voice 0
adb shell settings put system translate_during_calls_my_language en-US    # what YOU speak
adb shell settings put system translate_during_calls_your_language de-DE  # what THEY speak
```
(Check them first: here "my language" had been left on `de-DE`, so speaking English was recognised as German.) Text call has no
unmute option (by design you don't speak), so use a normal call on the S10.
Better translations: Galaxy AI's "Process data only on device" is `settings put system prevent_online_processing 0|1`
(1 = offline models only). Gemini / Google Translate cannot replace call translation: Android only lets system apps
capture call audio, and the uplink limit stays anyway. Use Google Translate's Conversation mode face to face (it also
has Swahili and Luganda, which Samsung's packs don't).

After the reboot audioserver stays up and no tombstones appear. Tested in calls: Live translate and Text call no longer drop the audio; the translated / typed replies are spoken on the S10's own speaker, and the other side hears only the real voice (the HAL limit). Remove the module before updating the ROM.

Reading tombstones: `adb shell su -c 'grep -m1 "#00 pc" /data/tombstones/tombstone_NN'`.

Finding a missing provider: open the screen, `adb logcat | grep -i -E "LanguagePack|ScsApi"`, then walk the class with a dex lister.

ExtremeROM does not bundle Language Core either. Its framework hook (`unica/mods/knoxpatch`, SamsungPropsHooks) only reports
model SM-S721B to a few Samsung apps (Health, Find My Mobile, Routines, ...).

### Recipe: a Samsung button or screen does nothing (missing system app)

YuROM leaves out several Samsung system apps. The symptom is a button that does nothing or an empty screen. Find the
missing package in logcat while tapping it:
```bash
adb logcat -c   # then tap the button
adb logcat -d | grep -E "ActivityNotFoundException|does not exist|Package not found|ScsApi@Feature"
```
Seen on this ROM:
| Symptom | Log line | Missing package (APKMirror name) |
| --- | --- | --- |
| Settings > Language packs empty | `ScsApi@Feature: dump(), com.samsung.android.intellivoiceservice does not exist` | Samsung Intelligence Voice Services |
| Call history: chat/transcript button does nothing | `ActivityNotFoundException ... com.samsung.android.callassistant/...CallAssistViewerActivity` | Call Services (CallAssistViewer) |
| Gallery > Edit: "App not installed" for Photo Editor | `INSTALL_FAILED_REJECTED_BY_BUILDTYPE` | Samsung Photo Editor |

Then: download the newest **Android 17** build from APKMirror, check `apksigner verify --print-certs` shows the ROM's platform
cert (34df0e7a...), check `<uses-native-library required="true">` entries exist on the phone, wrap it as `/system/app/<Name>`
in a Magisk module (ASKS refuses platform-signed APKs as user apps), reboot. Some activities are protected by a Samsung
permission (CallAssistViewer needs `com.samsung.android.callassistant.permission.TEXT_CALL`), so `am start` from adb reports
"does not exist"; test from the app that normally opens it.

Helper used: a small script that copies the APK to `system/app/<Name>/<Name>.apk`, extracts `lib/arm64-v8a/*.so` to
`system/app/<Name>/lib/arm64/`, writes `module.prop` and zips it for `magisk --install-module`.

## Instagram downloads that WhatsApp status refuses ("Couldn't add")

All failing files were **AV1** (`av01`, one VP9). The one that uploaded was **H.264** (`avc1`). Meta encodes most Reels
in AV1, and the S10 has no AV1 hardware decoder (only the software `c2.android.av1-dav1d.decoder`). Check a file's codec
without ffprobe by reading the `stsd` box (`ftyp/mdat/moov > trak > mdia > minf > stbl > stsd`; the first 4 bytes after its
header give `avc1` / `av01` / `vp09` / `hvc1`). Fix in Piko: **Download options > Video variants > 1280x720** gives H.264 and uploads fine; **Download current media** picks the 1080p AV1 copy. Or set an external downloader (YTDLnis, `com.deniscerri.ytdl`, yt-dlp based), or re-encode (`ffmpeg -i in.mp4 -c:v libx264 -c:a copy out.mp4`).

## Playing audio INTO a phone call on the S10 (Exynos 9820 ABOX): the tunnel and the light

Goal: make Text call / Live translate replies reach the other person. Android's way (an `INCALL_MUSIC` output to
`TELEPHONY_TX`) is impossible here: the exynos9820 HAL refuses it (`requested to open un-supported output`). But the call
itself runs inside Samsung's **ABOX** audio DSP, and ABOX routing is plain ALSA mixer controls (card 0, `ABOX ...`), so the
HAL can be bypassed. On 2026-11-19 a 1 kHz tone was played into a live call and the other phone heard it.

### What failed first, and why (so nobody repeats it)

| Try | Why it failed |
| --- | --- |
| Add `Telephony Tx` + `incall_music_uplink` to `audio_policy_configuration_sec.xml` | HAL: `requested to open un-supported output (-22)` |
| Tone into `ABOX VPCMIN_DAI0_B` / `VPCMIN_DAI1`, even replacing `VPCMIN_DAI0_A` | `VPCMIN` is only a side copy for call recording; the voice kept going through |
| `ABOX NSRC0 = SIFS0/1/2` | only NSRC0 was switched; **NSRC1 still carried the mic**, and nothing was playing into the SIFS |
| Codec (Madera CS47L93) mixer `AIF1TX1 Input 2 = Tone Generator / AIF1RX` | that run never happened (script timed out), not concluded |
| Anything inside Text call | Text call calls `setMicrophoneMuted(true)` -> HAL `voice_set_mic_mute` -> `AudioRil setTxMute`, the **modem mutes the whole uplink** |
| tinyplay / tinycap | the ABOX firmware reports no stream position for WDMA5 (and RDMA8 here) during calls: streams time out after 1 s |
| tinypcm reading a file with `-q` (real time) | it drops what it can't play now, hits end of file in milliseconds and exits |

### The light: gsm2sip

Searching "inject audio into call Exynos ABOX" found **[pulpoff/gsm2sip](https://github.com/pulpoff/gsm2sip)** (an Android
GSM-SIP gateway). Its README section ["The Galaxy S10e: past the HAL, through the ABOX"](https://github.com/pulpoff/gsm2sip#the-galaxy-s10e-past-the-hal-through-the-abox)
and `DeviceProfile.kt` (`exynos9820()`) give the working chain, verified on a live call on the S10e (same SoC):
```
agent -> RDMA8 -> SPUS OUT8 -> SIFS2 (24-bit) -> ABOX NSRC0 + NSRC1 (the voice processor's 2 uplink inputs) -> modem
pacer:  ABOX NSRC4 = SIFS2 -> WDMA5 captured and discarded (a SIFS is only clocked while a capture runs through it)
```
Rules found the hard way (theirs, confirmed here): switch **both** NSRC0 and NSRC1; SIFS2 Width 24 (16 buzzes); play ~10 dB
down; never mute the mic through Android (the HAL mutes the whole uplink); WDMA5/RDMA8 need **`abox_pos.ko`**, a small GPL
kernel module that reports the DMA positions the firmware doesn't (source: `tools/abox-pos/abox_pos.c`).

### Working recipe on this phone (YuROM, ArtisanKRNL 4.14.356-openela)

`abox_pos.ko` from gsm2sip loads on ArtisanKRNL (vermagic `4.14.356-openela-rc1 SMP preempt mod_unload modversions aarch64`,
built without symbol CRCs; it checks the vendor struct layout against the device tree and refuses if it doesn't match):
```bash
insmod /data/local/tmp/abox_pos.ko rdma=0x100 wdma=0x60     # dmesg: "abox_pos: watching 20 DMAs"
# during the call:
tinymix -D 0 set "ABOX SIFS2 Width" 24
tinymix -D 0 set "ABOX SPUS OUT8" SIFS2;  tinymix -D 0 set "ABOX SIFS2" "SPUS OUT8"
tinymix -D 0 set "ABOX NSRC4" SIFS2
touch /data/local/tmp/tone_on
( while [ -e /data/local/tmp/tone_on ]; do cat tone1k_16k_mono.raw; done ) |   tinypcm play -D 0 -c 2 -r 16000 -b 16 -p 160 -m -w 3000 -d 8 -n 3 -P 17 &      # RDMA8 + pacer WDMA5
tinymix -D 0 set "ABOX NSRC0" SIFS2;  tinymix -D 0 set "ABOX NSRC1" SIFS2         # the caller now hears the tone
# undo: NSRC0/1 = UAIF0, rm tone_on, kill tinypcm, NSRC4 = RESERVED, SPUS OUT8 = SIFS0, SIFS2 = "SPUS OUT6", Width 16
```
Tools: `tinymix`/`tinyplay`/`tinycap` built from [tinyalsa v2.0.0](https://github.com/tinyalsa/tinyalsa) with the NDK
(`aarch64-linux-android30-clang -static -Iinclude utils/tinymix.c src/*.c -ldl`); `tinypcm` and `abox_pos.ko` from gsm2sip.
Copies + SHA256 in `D:\OS\S10 custom rom\3_fixes\call_audio\`.

### Working around adb dropping during calls

On this phone adb goes offline (sometimes "unauthorized") the moment a call starts, and adb over Wi-Fi was blocked by the
agent's safety check. So every test ran as a **script on the phone**: armed over adb, it waits for the call
(`tinymix get "ABOX NSRC0 Bridge"` turns On), runs the steps on a timer, restores everything and writes a log that is read
after replugging. Keep only one armed copy (a helper lists/stops them; never `pkill -f`, it matches its own shell).

### Text call working: the final, simpler solution (no kernel module needed)

Getting Text call's own read-aloud into the call took four more rounds:

| Try | Result | Lesson |
| --- | --- | --- |
| RDMA0 (HAL playback) moved to SIFS2 (`SPUS OUT0 = SIFS2`) | RDMA0 restarts 6x in 15 ms and gives up; Text call says "wait for current response to be sent" | a HAL stream won't start on a SIFS with no real output behind it (and SIFS2 was clocked at 16 kHz) |
| also moved RDMA4 | **both phones silent** | RDMA4 (2ch 32 kHz, opened at call start) is the **downlink**; never move it |
| pacer capture alone (`tinypcm cap -d 17`) | `read: stalled: no frames moved` | SIFS2 needs something playing into it to be clocked |
| **uplink inputs read SIFS0** (`NSRC0 = NSRC1 = SIFS0`), playback left alone | **replies heard on the other phone** | SIFS0 is the earpiece mix, always clocked in a call; costs an echo, because SIFS0 also holds the downlink |

Final: switch only while a reply is spoken. `/proc/asound/card0/pcm0p/sub0/status` shows `RUNNING` while RDMA0 plays.
Text call mutes the uplink (`setMicrophoneMuted(true)` -> `voice_set_mic_mute` -> `AudioRil setTxMute`); undo it as root with
`service call audio 46 i32 0 s16 com.android.shell i32 0 s16 ""` (IAudioService.setMicrophoneMute; 43 = isMicrophoneMuted.
The numbers are build-specific: read `TRANSACTION_*` from `framework.jar`'s `IAudioService$Stub` static values, and note that
dex `null`/`boolean` static values carry no payload bytes, or every later number is wrong).

Magisk module `textcall_uplink` (service.sh + a static tinymix), loop during a call every 100 ms:
```
RDMA0 RUNNING and mic muted (= Text call)  -> setMicrophoneMute(false); ABOX NSRC0 = NSRC1 = SIFS0
RDMA0 idle for 0.4 s                        -> ABOX NSRC0 = NSRC1 = UAIF0; setMicrophoneMute(true)
```
Gating on "mic muted" keeps normal calls untouched (a normal call never has the mic muted). Verified on 3 calls: Text call
replies read on the other phone, their speech still transcribed, echo only while a reply plays, normal call unchanged.
`abox_pos.ko` and the RDMA8 pacer are not needed for this; they are only for playing your own audio stream into a call.

**v2: Live translate too.** Live translate plays two voices on RDMA0: the outgoing translation (must go up) and the incoming
translation for you (must not). RDMA0 status can't tell them apart, but the in-call app logs every outgoing utterance
(Live translate reuses the Text call speech engine, so both show as `TextCall@`):
```
SCallUI: TxAudioSynthesizerProcessor(TextCall@...) - setSpeakState, SPEAKING   -> uplink = SIFS0, unmute
SCallUI: TxAudioSynthesizerProcessor(TextCall@...) - onDone                     -> uplink = UAIF0, previous mute back
```
The module's `service.sh` now follows `logcat -v brief -T 1 -s SCallUI:I` (read with `read -t 1` so a 45 s watchdog and a
call-ended check still run). Verified: Live translate (my language en-US, theirs de-DE, "Mute my voice" off) sends your German
translation to the other phone and keeps their translation on yours; Text call unchanged. mksh pitfall: `${var##*Name(}`
inside a `case` arm fails with "no closing quote"; avoid `(` in parameter expansions, and always `sh -n` the script on the phone.

**v3/v4: Bluetooth, and five daemons at once (mistakes worth remembering).**
- In a Bluetooth call the HAL sets the uplink to the headset: `incall_wb-bt-sco-headset-in` -> `ABOX NSRC0 = NSRC1 = UAIF3`
  (16-bit, 16 kHz). v1/v2 restored a hard-coded `UAIF0` (phone mic) after every outgoing voice, so the caller heard the phone,
  not the Oraimo headset. v3 saves the real NSRC0/NSRC1 values first and restores those.
- Feeding SIFS0 (24-bit) into a call that started on UAIF3 (16-bit) buzzes (the same width rule gsm2sip documents), and
  setting SIFS0 to 16-bit while speaking broke the headset audio. v4 skips Bluetooth calls (unless the flag file
  `/data/local/tmp/textcall_uplink.bt` exists for testing), so the headset always works; outgoing translation over BT is open.
- `kill <pid>` on a mksh script that sits in `logcat | while read` does **not** stop it (and leaves the pipeline's subshell),
  so each "restart" added another copy: five daemons toggled mute and routing against each other (mic icon flickering,
  silence, buzz, an emptied log). Fix: `kill -9` every PID (parent, `logcat`, subshell) and verify with
  `ps -A -o PID,PPID,NAME,ARGS | grep service.sh`; v4 also kills older copies of itself at start (single instance).
- **Live translate's listener loop.** With both NSRC0 and NSRC1 on SIFS0, Live translate kept "typing" by itself even with the
  phones in different rooms. The HAL opens a "Voice Call TX" capture on PCM 14 = **WDMA2, fed by NSRC1**; Live translate's
  LOCAL (my speech) recognizer listens there, so it heard its own German voice, translated it and spoke again. A/B test:
  injection off -> no ghosts; NSRC0 only -> no ghosts but the caller hears nothing (the modem uses NSRC1). The modem and
  the LOCAL recognizer share NSRC1, so they can't be separated at the NSRC level. The logs tag recognition as
  `executeSttResults(LOCAL<id>)` / `REMOTE<id>`, and the outgoing voice reuses the LOCAL id (`TextCall@<id>`), so v4 skips
  utterances whose id came from LOCAL (flag `/data/local/tmp/textcall_uplink.lt` re-enables). Result: Text call replies go
  to the caller; Live translate works as on stock S10 (one way) without the loop. Open: an AP echo-canceller route
  (`MCD_TXSE*` with `REFEXT4CH`) might remove the voice from the recognizer's tap.
- **v5: the ghost filter (Live translate works both ways, no loop).** Every recognized phrase has an id, and its spoken
  translation reuses it (`executeSttResults(LOCAL<id>)` ... `TextCall@<id>`). The first log line of a new phrase marks when
  recognition started. A phrase that **starts while the daemon is injecting, or within ~1.5 s after**, is the recognizer
  hearing our own translation, so its id goes into `ghost_ids` and its translation is not injected. Since that ghost
  translation then only plays locally, the recognizer doesn't hear it and the loop dies after one step. Real phrases
  (started while not injecting) are forwarded. Tested: each translation reached the second phone, typing stops when
  you stop talking, log showed 2 ghosts blocked; Text call unchanged. Flags: `.nolt` (don't forward Live translate),
  `.off` (forward nothing), `.bt` (also act in Bluetooth calls, still buzzes), `.mode n0|n1|both` (experiments only).
- **v6: Bluetooth works too.** The earlier BT buzz test was contaminated (five daemons). A clean test with format logging:
  `SIFS0 24bit/48000Hz, UAIF3 16bit/16000Hz, UAIF3 SPK=SIFS2, SIFS2 16bit/16000Hz`. In a Bluetooth call the headset is fed
  from **SIFS2**, not SIFS0, so the read-aloud is in SIFS2 and SIFS0 is an unrelated 24-bit mix (feeding that = buzz).
  v6 reads `ABOX UAIF3 SPK` and injects that mix (SIFS2, already 16-bit like the BT uplink): no buzz, Text call and Live
  translate reach the caller over the Oraimo headset, ghost filter still works. Rule: inject the mix that feeds the active
  output (`ABOX UAIF0/1 SPK` for phone, `UAIF3 SPK` for BT), and it must match the uplink source's width. BT is on by
  default; `.nobt` turns it off. WhatsApp/VoIP calls don't use the CP bridge, so the daemon ignores them.
- **v7: don't re-mute after a Live translate voice.** Live translate mutes the mic only while it speaks and unmutes it
  itself. The daemon saw "muted" at the start, unmuted to send the translation, then re-muted 0.3 s after `onDone`,
  i.e. after Live translate had already unmuted, so the mic stayed muted (noticed when the user went back to the call
  screen). v7 restores the mute only for Text call utterances (mic muted for the whole call), not for LOCAL (Live
  translate) ones.
- **v8 (current): the mic still showed muted after Live translate, because the daemon lagged 5-13 s.** In a Bluetooth
  Live translate call the user typed a few messages, then spoke, then pressed back: the mic was muted. Two causes:
  1. **Lag.** The in-call UI logs hundreds of `SCallUI` lines a second. The daemon read every line in mksh (case match
     plus a `tinymix` call on each loop pass), so it fell 5-13 s behind the log. It re-muted (`AudioRil setTxMute` at
     22:50:49) in the middle of a real Live translate phrase, and the same lag made that phrase look like it started
     "while injecting", so the ghost filter dropped it.
  2. **Typed messages in Live translate are not LOCAL.** They get epoch-timestamp ids (`TextCall@1795...`), so v7 saw
     `lt=0` and restored the mute after them, but Live translate keeps the mic open.
  Fixes: let logcat filter (`logcat -v brief -T 1 -s SCallUI:I -e '<regex>'`, regex
  `TxAudioSynthesizerProcessor.*(SPEAKING|onDone|onError|STOP|IDLE)|executeSttResults.LOCAL[0-9]+. - addSttTextCallMessage, even`),
  so the shell only sees a few lines per utterance; set `lt_session=1` on the first LOCAL phrase and never re-mute for
  the rest of that call; reset `lt_session`, `lt_ids`, `ghost_ids` when the call ends. The single-instance cleanup had to
  match the new logcat command line too (`"logcat -v brief -T 1 -s SCallUI:I"*`). Verified 2026-11-19: Bluetooth and
  phone-earpiece Live translate, typed + spoken, mic not muted after pressing back, Text call still re-mutes as Samsung
  intends. Lesson: a shell daemon that follows logcat must filter in logcat (`-e`, tag filters), never in the shell, or it
  drifts behind and every time-based decision (ghost window, mute restore) goes wrong.
- **Headset connected during a call has no call audio, dialer Bluetooth button greyed out.** `dumpsys bluetooth_manager`
  showed A2DP connecting fine but the HEADSET (HFP) profile timing out after 30 s and the retry failing, after which the
  device's "Calls" switch was off (media only). Turning Calls back on logged `HFS-setConnectionPolicy ..., 100` and HFP
  connected. Not the daemon (no log activity). Connect the headset before the call, or check Bluetooth > device > Calls.
- **Games (Call of Duty Mobile) voice chat uses the phone mic, not the Bluetooth earbuds' mic: normal, not a ROM bug**
  (checked 2026-12-05, Oraimo BoomPop Pro with Oraimo "game mode" on). For 3 minutes of a match, `dumpsys audio` RecordActivityMonitor showed
  `source client=MIC, 1ch 16000Hz ... pack:com.activision.callofduty.shooter`, audio mode 0 (not IN_COMMUNICATION), and
  `mScoAudioState` inactive/`requested: false`. In the APM log, `getInputForAttr() source 0` gave `found device type is 0x80000004`
  (AUDIO_DEVICE_IN_BUILTIN_MIC). Game sound reaches the earbuds over A2DP, which carries no mic at all. The headset mic needs
  HFP/SCO, and only the app can ask for it (`setCommunicationDevice`/`startBluetoothSco`). CoD doesn't ask, because SCO would turn
  game audio into mono 16 kHz call quality. Earbud "game mode" only lowers A2DP latency. Options: wired earphones with a mic, or a
  "Bluetooth mic" app that forces SCO (call-quality game sound). Don't hook the game, because anti-cheat can ban the account. Side effect seen:
  `startInput(...) preempting hotword(...)`, so "Hey Google" pauses while the game holds the mic. Also normal.
- **Leftover experiment flags.** After the NSRC0-only test, the command that removed `textcall_uplink.mode` sat behind a
  `sh -n ... || exit 1` that failed, so it never ran, and Text call silently stayed on NSRC0 (nothing reached the caller).
  After any experiment, list the flag files (`ls /data/local/tmp/textcall_uplink.*`) and check the log's `mode=` field.
Daemon detail: `ps -A -o PID,PPID,S,NAME` shows its `sleep` child; reading `/proc/*/status` PPid from a quoted `su -c` line
missed it and made a healthy loop look stuck.

## Upgrading R34 -> R37 r6 (2026-12-01/02): backup, clean install, root, restore

R37 is the dev's "final" line: r1 (11-19), r3, r5 (GitHub `yuefdev/YuROM-Ultra` releases), **r6 (11-23, only on the dev's
Google Drive)**. The dev integrated much of what we did on R34: Intelligence Voice Services, Call Services, TTS, Smart View +
Nearby Service, Quick Share, Link to Windows, Capture, Routines, Photo Editor, Digital Wellbeing, Find My Mobile, Cloud,
Weather, the RealTimeToken freeze fix, CSC (SWC), the data-subscription fix, HDR mapping, Bixby key. Not integrated: our
Text call / Live translate uplink (ABOX), the VOICE_TX audioserver crash patch (library byte-identical to R34's).

### 1. Back up everything (Format Data erases internal storage)
All over USB with root, to `phone_backup/<date>/` on the PC (D: had to have room for ~13 GB):
```bash
adb exec-out "su -c 'cd /sdcard && tar -cf - --exclude=./Android/data/com.activision.callofduty.shooter --exclude=./Android/obb .'" > sdcard.tar
adb shell "su -c 'am force-stop com.whatsapp'"            # consistent DB
adb exec-out "su -c 'tar -cf - -C /data/data com.whatsapp'" > whatsapp_data.tar      # chats + files/key
adb exec-out "su -c 'tar -cf - -C /sdcard/Android/media com.whatsapp'" > whatsapp_media.tar
adb exec-out "su -c 'tar -cf - -C /data/data com.android.providers.telephony com.samsung.android.providers.contacts com.samsung.android.app.notes'" > providers.tar
for p in $(adb shell pm list packages -3 | sed 's/package://'); do mkdir -p apks/$p; for f in $(adb shell pm path $p | sed 's/package://'); do adb pull $f apks/$p/; done; done
for p in efs sec_efs cpefs param persistent keystorage steady; do adb exec-out "su -c 'dd if=/dev/block/by-name/$p'" > part_$p.img; done   # IMEI etc.
adb shell bmgr backupnow --all          # Google's own backup (contacts/SMS/settings), from adb, no taps
```
- `adb exec-out` keeps binary streams intact (plain `adb shell` would mangle them).
- Git Bash `tar` treats `D:/...` as a remote host: use `tar --force-local -tf file.tar` to verify.
- Skip game data (Call of Duty 49 GB): reinstall from Play. Take a final WhatsApp/photos copy right before wiping.

### 2. Download and verify
GitHub releases download fine with curl. Google Drive folders: list files (with IDs) through the public view
`https://drive.google.com/embeddedfolderview?id=<folder>`, download with
`https://drive.usercontent.google.com/download?id=<id>&export=download&confirm=t`. Check every zip with the dev's
`SM-G973F_SHA256SUMS.txt` (`grep _r6_ SUMS | sha256sum -c -`).
The r6 installer checks: TWRP, device beyond1lte, bootloader `G973FXX[US][G-Z]*`, unlocked, **fresh ext4 /data** (no
system/ user/ data/ dirs), system and vendor **>=** expected sectors (so the ExtremeROM-enlarged partitions pass; R34 needed a
patch), no busybox needed. No repartition, no EFS/modem/bootloader writes.

### 3. Install (all over adb from ExtremeROM TWRP 3.7.1_12)
```bash
adb reboot recovery
adb shell twrp format data            # mke2fs ext4 (the TWRP format, not f2fs); then reboot recovery once
adb shell 'mkdir -p /data/media/0/R37_r6'; adb push <7 zips> /data/media/0/R37_r6/      # ~17 MB/s
adb shell 'cd /data/media/0/R37_r6 && sha256sum *.zip'                                    # compare with SUMS again
adb shell 'umount /system_root /system /vendor; Z=/data/media/0/R37_r6/..._r6_INSTALLER.zip;
  unzip -p $Z META-INF/com/google/android/update-binary > /tmp/ub && sh /tmp/ub 3 1 $Z'  # "readback passed"
adb exec-out 'dd if=/dev/block/by-name/boot' > r6_boot_from_phone.img                     # for Magisk later
adb reboot
```
First boot ~3 min, Kiswahili setup screen by default. After setup, adb shows `unauthorized`: `adb kill-server;
adb start-server` re-triggers the Allow prompt.

### 4. Root with Magisk 31.1 (what others on XDA could not get working)
1. Patch the boot on the phone without root, using the official APK's own script (GitHub release, signer CN=John Wu):
   extract `lib/arm64-v8a/lib*.so` (rename `libmagiskboot.so` -> `magiskboot` etc.) + `assets/boot_patch.sh`,
   `util_functions.sh` to `/data/local/tmp/mg`, then
   `KEEPVERITY=false KEEPFORCEENCRYPT=true ./busybox sh boot_patch.sh boot.img` -> `new-boot.img`.
2. TWRP: `dd if=/tmp/boot.img of=/dev/block/by-name/boot`, compare sha256 of partition and file.
3. Boot: logcat shows `Magisk 31.1 daemon started` then **`Magisk environment incomplete, abort`**. Open the Magisk app:
   "Requires additional setup" -> OK -> reboot. (This is the "Magisk: Not installed" others report: the app step is
   needed once.)
4. `su` from adb is refused: logcat `su: request rejected (2000)`, no prompt. Magisk 31's daemon (`native/src/core/su/
   daemon.rs`) only allows policy Allow/Restrict; an unknown uid is Query = rejected, and the shell never shows up in the
   Superuser list. Fix: a one-off module whose `customize.sh` runs as root at install time:
   `magisk --sqlite "INSERT OR REPLACE INTO policies (uid,policy,until,logging,notification) VALUES (2000,2,0,1,1)"`
   then `touch $MODPATH/remove`. Installed via Magisk > Modules > + (file picker > Downloads). `su -c id` -> uid=0.
   (Editing `/data/adb/magisk.db` from TWRP is impossible: /data is FBE-encrypted there, names show scrambled.)
- uiautomator `bounds` are in a different scale from `screencap` on this phone: tap what the screenshot shows.
- After a reboot, `/sdcard` is not writable until the phone is unlocked once (FBE): `wm dismiss-keyguard` + swipe.

### 5. Restore
- Apps: `adb install-multiple -r -d apks/<pkg>/*.apk` per package (64 of 65; Gaming Hub refused a downgrade, fine).
- WhatsApp **before first launch**: install APK, `rm -rf /data/data/com.whatsapp/*`, untar, `chown -R <uid>:<uid>`,
  then **copy the app dir's own SELinux label** to everything (`chcon -R "$(stat -c %C /data/data/<pkg>)" /data/data/<pkg>`):
  `restorecon` gives `app_data_file:s0` without the per-app MLS categories (c246,c256,...) and the app can't read it.
  Media back to `/data/media/0/Android/media/com.whatsapp` (owner `media_rw`, like Android does). Opened with all chats.
  Script: `tools/restore_fix_app_selinux_ctx.sh`.
- SMS / call log: kill `com.android.phone` and the contacts provider, copy `mmssms.db`, `calllog.db`, `contacts2.db` back,
  chown + chcon like above (`tools/restore_sms_calllog_contacts_notes.sh`). SMS and call log came back. Contacts were all
  Google-account contacts (3339): the provider drops rows of accounts not on the phone; they return by signing in to Google.
- Files: untar DCIM/Pictures/Download/... into `/data/media/0`, `chown -R media_rw:media_rw`, `restorecon -RF`,
  `content call --uri content://media/none --method scan_volume --arg external_primary`.

### 6. Modules kept on r6 (decided by testing, not guessing)
| Module | Decision |
| --- | --- |
| `textcall_uplink` v8 | needed (not in ROM) |
| `audio_voicetx_crash_fix` | needed: r6 `libaudiopolicymanagerdefault.so` sha256 = R34 original `51a39bd6...` |
| `apex_bootloop_guard` | kept (safety) |
| `rtts_stub` | not needed: network loss -> `rtts_java_service ... Stop RTTS Time Observer` instantly, no Slow dispatch |
| `data_tile_fix` | not needed: `mActiveDataSubId=1` after boot |
| `hdr_dimming_fix`, `bixby_key_assist`, `omc_region_fix`, system-app modules | in the ROM now |

### 7. New finds on r6
- **ISehEngmode lookup flood.** system_server asks for `vendor.samsung.hardware.security.engmode.ISehEngmode/default`
  once a second (dmesg `avc: denied { find } ... default_android_service`). It filled the kernel audit rate limit
  (`audit_lost=16686`, `rate limit exceeded`), hiding every other SELinux denial. Same stub idea as RealTimeToken,
  generalised: `rtts_stub_src/hal_stub.c` (`hal_stub <descriptor> <instance>`, NDK 30). Running it for Engmode: 0 denials
  in 6 s, nothing crashed (client is native `lib.engmode.samsung.so`). Also the suspected cause of the 5 s Confirm-PIN lag.
- **Hotspot turns itself off (also S10e/S10+ on XDA): kernel too old for Android 17's posix_spawn.** SoftAP starts
  (`SoftApManager: Soft AP is started`), then Tethering logs
  `ERROR setting DNS forwarders failed, ServiceSpecificException: Remote I/O error (code 121)` and netd
  `Failed to send update command to dnsmasq (Broken pipe)`, and the AP is stopped 0.4 s later. `dumpsys netd` shows
  `tetherStartWithConfiguration(usingLegacyDnsProxy: true)` OK and `tetherDnsSet -> ServiceSpecificException(121)` 54 ms
  later. dnsmasq runs fine by hand (also with netd's arguments, also via `runcon u:r:dnsmasq:s0`), no SELinux denials,
  netd has the right capabilities, and a logging wrapper bind-mounted over `/system/bin/dnsmasq` was **never executed**:
  netd's child dies before execve. Cause (same as other Android 16/17 ports on old kernels): bionic's posix_spawn uses
  `close_range(CLOSE_RANGE_CLOEXEC)`, Linux 5.11+; the S10 kernel is `4.14.356-openela-rc1-ArtisanKRNL-v3.1.5+` and
  `/proc/kallsyms` has no close_range. References: github.com/Archfx/duo-de/pull/278 (bionic fallback),
  github.com/Rok23-byte/k2/pull/1 (kernel backport of close_range). Fix = kernel (backport) or a kernel-module hook.
  Debug helpers: `tools/debug_watch_netd_children.sh`, `tools/debug_dnsmasq_wrapper.sh`.
- One-time 5 s `Slow dispatch` in a system_server receiver at boot (not identified yet).

### 8. Hotspot FIXED: kernel built with a close_range backport (2026-12-02)
Built in WSL Ubuntu 24.04 (8 cores, 7 GB RAM, LTO build ~25 min):
1. Source: the dev's `YuROM_Ultra_V35_R37_Kernel_Source.tar.gz` (GitHub release v35-r37; sha256 file next to it). It contains
   `kernel/` and `release/` with `extracted-boot.config`, the dev's build script and `SOURCE.json`.
2. Compiler: the exact one from `/proc/version` (Android clang 13174946 = r547379), from AOSP prebuilts:
   `https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/main/clang-r547379.tar.gz` (1.1 GB).
   apt: bison flex libssl-dev libelf-dev bc cpio gcc-aarch64-linux-gnu gcc-arm-linux-gnueabi.
3. Config: `cp release/extracted-boot.config out/.config; make O=out ARCH=arm64 LLVM=1 LLVM_IAS=1
   CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnueabi- olddefconfig Image`. It equals the running
   `/proc/config.gz` except `CONFIG_KSU*` (KernelSU is built into the dev's kernels but its source is not in the tarball;
   irrelevant with Magisk).
4. Patch (`kernel_closerange/0001-close_range-backport-4.14.patch`, 121 lines): `__NR_close_range 436` in
   `include/uapi/asm-generic/unistd.h` (`__NR_syscalls` 435 -> 437; pidfd_open 434 was already backported) and in
   `arch/arm64/include/asm/unistd32.h` (`__NR_compat_syscalls` -> 437), `include/uapi/linux/close_range.h`
   (CLOSE_RANGE_UNSHARE/CLOEXEC), prototype in `syscalls.h`, `SYSCALL_DEFINE3(close_range)` in `fs/file.c`: CLOEXEC =
   `bitmap_set(fdt->close_on_exec, ...)` under `file_lock`; plain = `__close_fd` loop; UNSHARE -> -EINVAL.
5. Boot image: unpack the working Magisk boot with `magiskboot unpack -h`, replace `kernel` with the new `Image`,
   `magiskboot repack` (keeps Magisk's ramdisk), `dd` to `/dev/block/by-name/boot`, compare sha256, reboot.
6. Check: `/proc/version` shows the new builder (`root@bloodykheeng`), `/proc/kallsyms` has `sys_close_range`.
   Hotspot: `dnsmasq` runs as `dns_tether` under netd, `tetherDnsSet(...)` succeeds, AP stays enabled (state 13).
- Trap hit again: `su -c "pkill -f hal_stub; reboot"` killed its own shell (the cmdline contained "hal_stub"), so the
  reboot never happened and the "new kernel" check showed the old one. Never `pkill -f` with a pattern in the same command.
- `uname` date alone is not proof: compare the builder/host string.

### 9. Powered-off charging stuck on a static bolt: lpm cannot open the framebuffer (fix: SELinux rule)
Test: `reboot -p` with USB connected -> charger mode (no adb), then Power+Vol-down... (needed all buttons to leave), then
read **`/proc/last_kmsg`** (also readable from TWRP). lpm's own lines (`!@` prefix):
```
!@lpmui_drm : [Init] cannot find/open a drm device         (/dev/dri/card0..63: the S10 has no DRM)
!@lpmRenderer : [initRenderer] This project isn't drm!!!!
!@lpmui_fbdev : [Init] cannot open fb0 // path : /dev/graphics/fb0      (every 500 ms, forever)
!@ LPMAnimation : Failed to initialize gglRenderer ... Waiting module 500ms!!
```
`/dev/graphics/fb0` exists (ueventd `subsystem graphics`), label `graphics_device`; root opens it fine
(`FBIOGET_VSCREENINFO` 1440x3040 32 bpp). The donor's policy for the `lpm` domain
(`magiskpolicy --load /sys/fs/selinux/policy --print-rules | grep '^allow lpm '`) allows `gpu_device` (DRM) but **nothing on
`graphics_device`**. (setools 4.4 cannot read Android 17's policy; magiskpolicy can.) Fix = Magisk module
`lpm_charger_fix` with `sepolicy.rule`: `allow lpm graphics_device chr_file { ioctl read write getattr open map }` and
`dir { search getattr read open }`. Magisk loads module SELinux rules in magiskinit from the preinit dir, which works in
charger mode too. **WRONG, see 9b: Magisk does nothing in charger mode.**

### 9b. The real off-charging fix (verified 2026-12-02): the donor's SELinux mapping drops the S10's lpm rules
- **Magisk 31 aborts in charger mode by design** (`native/src/init/init.rs`: "Charger (off-mode charging) must abort before
  any normal-boot path" -> `recovery_or_charger()`), so module `sepolicy.rule`s AND boot-ramdisk `overlay.d/*.rc` scripts
  never run there. Anything charger-related must be in the ROM itself (vendor/system policy, rc files) or the kernel.
- The S10's own `vendor_sepolicy.cil` already has `(allow lpm_31_0 graphics_device_31_0 (chr_file (... open ...)))`.
  Vendor policy uses versioned names; the platform's `mapping/31.0.cil` must contain `(typeattributeset lpm_31_0 (lpm))`.
  The donor (Android 17) mapping maps `graphics_device_31_0` but **not `lpm_31_0`**, so all 67 S10 vendor rules for lpm
  were dead. Same for 626 of the 1864 versioned types the S10 vendor uses (e.g. `remotedisplay_31_0` 145 rules,
  `oneseg_mw`, `sem`, `secure_storage`, `at_distributor` ...): a ROM-wide porting gap to report.
- Fix: append `(typeattributeset lpm_31_0 (lpm))` to `/vendor/etc/selinux/vendor_sepolicy.cil` and rebuild
  `/vendor/etc/selinux/precompiled_sepolicy` (init uses the precompiled file while the plat/system_ext/product sha256
  files match, in every boot mode). Compile on the phone with its own secilc, exactly like init:
  ```
  /system/bin/secilc /system/etc/selinux/plat_sepolicy.cil -m -M true -G -N -c 31 \
    /system/etc/selinux/mapping/31.0.cil /system/etc/selinux/mapping/31.0.compat.cil \
    /system_ext/etc/selinux/system_ext_sepolicy.cil /system_ext/etc/selinux/mapping/31.0.cil \
    /product/etc/selinux/product_sepolicy.cil /vendor/etc/selinux/plat_pub_versioned.cil <vendor cil> \
    -o out.pol -f /sys/fs/selinux/null
  ```
  Proof first: compiling the unchanged inputs gave the same size and the identical rule set as the dev's precompiled file
  (`magiskpolicy --load <pol> --print-rules | sort`, 94638 rules, 0 diff). After the change the only difference is
  `type lpm { domain coredomain lpm_31_0 }`.
- `/vendor` will not remount rw from Android here; write it from TWRP: `mount -t ext4 -o rw /dev/block/by-name/vendor /mnt/v`,
  `cat new > /mnt/v/etc/selinux/...` (cat keeps label/mode), check sha256. Originals: `phone_backup/vendor_selinux_before_lpmfix/`,
  new files: `sepolicy_lpm_fix/`. Result: bolt -> battery animation with %, screen times out, unplug -> powers off.
- The vendor's own `/vendor/overlay/SoftapOverlay` (S10 values) is the right hotspot RRO; the donor's
  `/product/overlay/SoftapOverlay(QC)` (bridged AP, 6 GHz, OWE, SAE) was hidden with module `softap_s10_fix`
  (`.replace`) -> hotspot starts in ~5 s instead of ~15 s. Still open: Wi-Fi sharing (S10 legacy wifi HAL 1.0 reports
  mode0 {STA}{P2P|NAN} and mode1 {AP}, so HalDeviceManager tears STA down: `HalDevMgr: currentModeId=0, requestModeId=1`).
- Modules `lpm_charger_fix` and the boot `overlay.d/lpm_fix.rc` are useless (Magisk) and can be removed.

### 9c. Wi-Fi sharing (hotspot + Wi-Fi together) FIXED: SELinux again, then all 489 dead mappings restored
- The S10's Samsung Wi-Fi HAL (`/vendor/bin/hw/android.hardware.wifi@1.0-service`, HIDL 1.4 base) already supports it:
  at start it logs `SecIsDualInterfaceSupported vendor.wifi.dualconcurrent.interface ...` and builds either
  **"wifisharing chip mode"** (one mode: {STA}+{AP} and {STA}+{P2P|NAN}) or "non wifisharing chip mode" (mode 0 STA,
  mode 1 AP -> Android must tear STA down: `HalDevMgr: currentModeId=0, requestModeId=1`).
- The property is set at boot by `macloader` (`setWifiSharingProperty`) from `/data/vendor/conn/.softap.info`
  (`DualBandConcurrency=yes`, `DualInterface=yes`; BCM4375 "rsdb" firmware). On this port: `macloader: Unable to set property
  ... PROP_ERROR_PERMISSION_DENIED` and the HAL `Access denied finding property ...` -> rValue 0 -> non-sharing mode.
  The donor's plat_property_contexts labels it `exported_wifi_prop`; `exported_wifi_prop_31_0` was unmapped too, and the
  S10 vendor policy never had read/set rules for the HAL/macloader on it (stock labelled it as a vendor prop).
- Android 17's wifi APEX (`service-wifi.jar`) has no Samsung sharing path any more, only AOSP HalDeviceManager logic, so the
  HAL combination is the only way.
- Fix (vendor policy, compiled like 9b, written from TWRP; files in `sepolicy_full_mapping_fix/`):
  1. **All restorable mappings**: of the 626 `*_31_0` types the S10 vendor uses but the donor mapping lacks, 489 still exist
     as platform types -> `(typeattributeset X_31_0 (X))` for each (`mapping_restore.cil`; 11 gone, 126 declared in vendor).
     Rules printed by magiskpolicy: 94638 -> 99476. Includes lpm, exported_wifi_prop, remotedisplay (Smart View mirroring).
  2. `wifi_sharing_rules.cil`: `(allow macloader exported_wifi_prop (property_service (set)))`, `(allow macloader
     exported_wifi_prop (file (read getattr map open)))`, `(allow hal_wifi_default exported_wifi_prop (file (read getattr map open)))`.
- Result: `wifisharing chip mode`, `availableModes=[{id=3 ... {STA}+{AP} ...}]`; `cmd wifi start-softap` with Wi-Fi
  connected: STA stays connected, `swlan0` UP with 172.17.x.x, dnsmasq runs (needs the close_range kernel, 8).
- Lesson: on a port, check `dmesg`/logcat for "Access denied finding property" and "PROP_ERROR_PERMISSION_DENIED" in vendor
  daemons, and compare `vendor_sepolicy.cil`'s `*_31_0` names against the platform `mapping/<ver>.cil`; missing mappings
  silently disable whole groups of stock vendor rules (no avc denials for things that are simply never allowed... they do
  show, but are drowned by other spam).
- `/efs/lpm/lpm_info.log` shows lpm's last good runs on 2026-11-17 (before YuROM).
- `xgsi-ueventd.sh` exiting 1 in charger mode is unrelated (it only chmods nodes from vendor ueventd.rc).

### 10. Engmode stub as a module
`engmode_stub` (hal_stub + the same sepolicy.rule as rtts_stub): runs `hal_stub vendor.samsung.hardware.security.engmode.ISehEngmode default` from service.sh.

### 11. Samsung Weather "Add current location" spins forever: SLocation was debloated (fixed 2026-12-02)
Symptom (also reported on XDA): Weather (`com.sec.android.daemonapp` 1.6.45.21) opens, but "current location" stays on "Searching...".
Its log says `E SemLocationManager: SLocationService is not supported`.

How it works (read from framework.jar and services.jar with `dexdump -d`):
- `SemLocationManager` gets the binder `sec_location` (`SystemServiceRegistry`). If it is null, every call logs "not supported" and returns -1.
- `SystemServer` ("StartSLocationService") calls `com.samsung.android.location.SLocationLoader.getSLocationService(context)`.
  That does `createPackageContext("com.samsung.android.location")`, loads `com.samsung.android.location.SLocationService` from that APK,
  runs it **inside system_server** and registers it as `sec_location`.
- YuROM removed the package (`com.samsung.android.location`, "SLocation"); only `/system/etc/sysconfig/preinstalled-packages-com.samsung.android.location.xml` is left.
  So `service list | grep sec_location` was empty.

Which APK: the class runs in system_server against the donor's framework, so it must match the platform.
- APKMirror family `samsung-electronics-co-ltd/slocation`. Release **2.2.68** = `compileSdkVersion 37` (Android 17), targetSdk 36, cert 34df0e7a (same Samsung key as the ROM).
- NOT the `samsung-location-sdk` family (that is `com.sec.location.nsflp2`, already installed), and NOT `v5.17tdb` (2017, Android 7).
- Donor check: `getprop ro.system.build.fingerprint` = S942B (S26) Android 17, One UI 9 (`ro.build.version.oneui` 90000).

Install: it requests only two MCF permissions and has no sharedUserId or libs, so a plain `/system/app` module is enough (no privapp xml, so no risk
of the "privapp permission not allowlisted" bootloop):
```
python -I tools/make_sysapp_module.py slocation_2268.apk SLocation slocation_system magisk_modules
adb push magisk_modules/slocation_system.zip /data/local/tmp/
adb shell su -c "magisk --install-module /data/local/tmp/slocation_system.zip"; adb reboot
```
Verify: `service list | grep sec_location` -> `sec_location: [com.samsung.android.location.ISLocationManager]`,
and logcat shows `SLocationLoader: get newInstance` / `invoke systemReady`. Bonus: `AutoWifi.Geofence: sec_location is ready`
(the "turn on Wi-Fi automatically" feature uses the same service). If it ever bootloops: hold Volume Down at boot (Magisk safe mode).
Result: Weather > Manage locations shows **Kampala with the location pin** (auto-detected), and the Weather+Clock widget works.

No Weather icon in the app drawer: Weather ships `com.samsung.android.weather.app.AppLauncherActivity` with `android:enabled=false`
(its own setting "Show Weather on Apps screen" flips it). Root shortcut:
`su -c "pm enable com.sec.android.daemonapp/com.samsung.android.weather.app.AppLauncherActivity"`

### 12. Home screen redesign + coder wallpaper (2026-12-02)
- Wallpapers made with Pillow (`tools/make_coder_wallpaper.py`, 1440x3040, Cascadia Code): lock = editor card with a `bloodykheeng.ts`
  object + contribution graph, placed between the clock and the shortcuts; home = faint `{ bk }` monogram behind the widget and a
  `git push` prompt + graph in the middle band.
- Setting a wallpaper from adb: `cmd wallpaper` has no set command on Android 17, and `ATTACH_DATA` to Samsung's
  `dressroom/SetAsWallPaperActivity` closes at once. What works: push to `/sdcard/Pictures`, media-scan, `am start -a VIEW -d content://media/external/images/media/<id> -p com.sec.android.gallery3d`,
  then More options > Set as wallpaper > Home screen / Lock screen > Done (driven with `uiautomator dump` + `input tap`).
- One UI 9 launcher layout lives in `/data/data/com.sec.android.app.launcher/databases/OneUI.db` (Room). Tables `item` and `item_group`.
  `item_group`: 3/4 = home pages, 5 = hotseat, 8/10/11 = app-drawer pages. App on a page: `container_type 0, container_id <page>, position_x/y`.
  Hotseat: `container_id 5, rank`. Folder: `type 'folder'` + children with `container_type 1, container_id <folder id>, rank`. Widget: `type 'widget'`, `app_widget_id`, `spanX/Y`.
  `tools/launcher_layout.py` rewrites pages 3/4/5 (4x6 grid). Swap safely: pull db+wal+shm, edit (sqlite merges the WAL), `wal_checkpoint(TRUNCATE)`,
  then on the phone `am force-stop` launcher, `mv` the new file in, delete `-wal/-shm`, chown to the launcher uid, `chcon` to the old file's context, force-stop again.
- Widgets can't be bound from the DB (needs an appWidgetId). Add from the UI (Widgets > search "Weather" > "Weather and Clock" 4x1), then move it by
  editing its row (`container_id 3, position 0,0`). Tap it once to pick the location.
- Backup of the old launcher data: `phone_backup/launcher_before_redesign_2026-12-02/launcher_bk.tar` (databases + shared_prefs).
- v2 after feedback: lock card moved up to the middle (`code_card(img, 1150)`) so Now Brief at the bottom has room; home prompt moved up (`y = 930`).
  `launcher_layout.py` now keeps `type='widget'` rows when it rewrites the pages.
- ReVanced/Morphe apps all showed the same "V" icon: Morphe's custom-branding patch ships activity-aliases `morphe_<style>_<n>`
  (style = original / light / dark / black / play / play_black / custom; n = app-name variant, 1 = plain "YouTube" / "YT Music").
  Same thing the app's own Branding setting does: `pm enable <pkg>/<pkg>.morphe_original_1; pm disable <pkg>/<pkg>.morphe_custom_5`
  for `app.revanced.android.youtube` and `app.revanced.android.apps.youtube.music`. Find the alias names with `aapt2 dump xmltree` +
  `aapt2 dump resources` (label string + mipmap name). Launcher items pointing at the old alias vanish, so re-run the layout after.

### 13. Compass is back: Samsung Tools edge panel (2026-12-02)
Samsung's compass (plus ruler, level, flashlight) is the **Tools** edge panel = `com.sec.android.app.quicktool`, which YuROM leaves out.
APKMirror family `samsung-electronics-co-ltd/quick-tools` ("Samsung Tools"), 18.0.00.2, cert 34df0e7a, `sharedUserId android.uid.system`,
one arm64 lib, declares `QuickToolCocktailProvider` (`com.samsung.android.cocktail.provider`). Installed with
`make_sysapp_module.py quicktool.apk QuickTool quicktool_system` (plain /system/app). After reboot Settings > Display > Edge panels > Panels
lists **Tools**; tick it (direct: `am start -n com.sec.android.app.launcher/com.samsung.app.honeyspace.edge.edgepanel.app.setting.PanelSettingActivity`).
The compass asks once for location consent ("Next").

### 14. R37 r6 -> r7 without Format Data (2026-12-02, done)
r7 ([XDA #864](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/page-44)) adds camera Night/Doc scan/Food/Slow-mo, SmartCapture 6.2.45.2,
smoother QS blur, Extra Dim + Extra Brightness, rear HRM/SpO2, and a "verified upgrade" that keeps userdata. It does NOT mention the
close_range kernel (hotspot dnsmasq), Wi-Fi sharing, the lpm/charging mappings or SLocation, so ours are re-applied on top.

How the r7 installer decides "upgrade" (read `META-INF/com/google/android/update-binary` + `artisan/upgrade-sources.tsv`):
- Any unknown top-level entry in /data (other than lost+found, media, yurom_ota) = existing userdata = upgrade mode.
- Upgrade mode hashes the raw partitions vbmeta, dtb, dtbo, **boot**, system against the known r1-r6 images (boot: 6 allowed hashes),
  then vendor: exact image hash, OR (fallback "hotfix") a read-only mount whose `vendor_sepolicy.cil` sha256 is
  `4256de23...` (= the released r6 file) with the right model/incremental in vendor build.prop. Mismatch = abort, nothing written.
- So a Magisk/custom-kernel boot and our patched vendor cil would be refused. Before flashing: `dd` the stock r6 boot
  (`R37_r6/r6_boot_from_phone.img`, sha256 `2979c0ef...`, an allowed hash) and copy the original `vendor_sepolicy.cil` back.
  `precompiled_sepolicy` is not checked. Magisk itself lives in /data/adb and survives.
Where TWRP can read the zips: not /sdcard (CE-encrypted). `lsattr -d` shows `/data` itself has no `E` flag and a directory created at
runtime directly in /data is also unencrypted, so `mkdir /data/yurom_ota; chown 2000:2000; chcon u:object_r:shell_data_file:s0` lets
`adb push` stage the zips there (the installer looks for the DATA zips beside INSTALLER.zip).
Before the first r7 boot, disable modules that overlay r6 files: `audio_voicetx_crash_fix` (r6 lib) and `softap_s10_fix`
(it `.replace`s `/product/overlay/SoftapOverlay`, which r7 now ships on purpose).
SELinux fix for any release: `tools/make_sepolicy_mapping_fix.py <dir> <out.cil>` (reproduces the r6 fix exactly: 489 mappings + 3 Wi-Fi rules).

Prepared before flashing (all from the downloaded zips, nothing guessed):
- `DATA_6of6.zip` holds `images/{vendor/0000,0001,dtb,dtbo,boot}.part` (offsets in the installer's `artisan/chunks.tsv`).
  `unzip -p` + concatenate = r7 `boot.img` (sha256 `6391318e...`) and `vendor.img` (ext4).
- r7 kernel = same ArtisanKRNL v3.1.5 rebuilt **without KernelSU** (0 "kernelsu" strings vs 424 in r6). Our close_range Image was built
  from r6 source minus `CONFIG_KSU`, so it drops in: magiskboot unpack r7 boot, `cp Image kernel`, repack, then Magisk `boot_patch.sh`
  (`magiskboot cpio ramdisk.cpio test` returns 1 = Magisk-patched).
- r7 vendor SELinux files via WSL `debugfs -R "dump /etc/selinux/<f> <tmp>/<f>" vendor.img` (`tools/wsl_extract_vendor_sepol.sh`;
  no spaces allowed in the debugfs target path). The three `precompiled_sepolicy.*_and_mapping.sha256` equal r6's, so the platform policy
  is unchanged and the r6 system cil files can be used to build the r7 fix before flashing.
- r7's own new Wi-Fi rules are written on `exported_wifi_prop_31_0`, and r7 still lacks `lpm_31_0` / `exported_wifi_prop_31_0` mappings,
  so without our fix the dev's rules are dead and the bolt-only charging comes back.
- Compiled with the init secilc command on the phone: the unmodified r7 cil gives the same rule set as the shipped `precompiled_sepolicy`
  (94,650 rules, identical sorted `magiskpolicy --print-rules`); fixed = 99,496 rules, lpm rules identical to the working r6 fix.
- `tools/twrp_r6_to_r7_upgrade.sh` does the TWRP part in one go: stock r6 boot back, original vendor cil back, run the r7
  `update-binary 3 1 INSTALLER.zip`, then our boot and the fixed vendor policy.

Result (2026-12-02): `adb reboot recovery`, then `adb shell sh /data/yurom_ota/ours/twrp_r6_to_r7_upgrade.sh` in ExtremeROM TWRP 3.7.1_12
(TWRP mounted /data and read /data/yurom_ota fine; no decrypt needed). The installer's `ui` lines fail over adb
("can't create /proc/self/fd/1") but it exits 0; verify instead: system first 5910769664 bytes sha256 = r7 `46cd42b7...`,
boot = ours `a74b5c10...`, dtb/dtbo unchanged. First boot ~65 s, all apps/data/WhatsApp/accounts kept, Magisk 31.1 root still works,
modules kept. Checked live: SmartCapture 6.2.45.2, `com.yurom.updater`, MAX86915 HRM sensors, our kernel (`root@bloodykheeng` in /proc/version),
`sec_location`, Samsung Tools, live policy (`magiskpolicy --load /sys/fs/selinux/policy --print-rules`) has the lpm rules and
`allow macloader exported_wifi_prop property_service { set }`. r7 no longer ships `/product/overlay/SoftapOverlay(QC)`, so `softap_s10_fix` is obsolete.
### 15. After r7: "power button turns the phone off", no off-charging, frozen screenshot bar = a failing microSD (2026-12-02)
User report: long-press power = screen goes black (no menu), then Samsung logo on the next press; Power off + charger = black, then it
booted normally on the wall charger; the screenshot toolbar froze during a call.
- `getprop ro.boot.bootreason` = `shutdown,userrequested`, but `/sys/fs/pstore/dmesg-ramoops-0` + `/proc/last_kmsg` show
  `softdog: Initiating panic` / `Kernel panic - not syncing: Software Watchdog Timer expired 100s` 100 s after the shutdown started.
- init's shutdown log: `####3.send volume shutdown to vold start` -> `vdc volume shutdown` never returns; `sysrq: Emergency Sync` every 30 s;
  kworker stuck in `iterate_supers` (sync). So the phone never powers off (black screen, no lpm), then the watchdog reboots it.
- Root cause: `dwmmc_exynos 13d00000.dwmmc2: Timeout waiting for hardware interrupt` (dwmmc2 = microSD), `mmcblk0: error -123 transferring data`,
  `I/O error, dev mmcblk0` - already during normal use (1051 s, 1061 s) and again in the unmount. The card reports
  `/sys/block/mmcblk0/device/manfid` = `0x000000`, name `USD`, date 12/2021 (no-name / likely counterfeit), 92 % full.
- Why it showed up now: the Camera saved to the SD card (`shared_prefs/com.sec.android.app.camera_preferences.xml`: `<string name="storage">1</string>`),
  and the r7 camera tests wrote photos/slow-mo videos there. Set to `0` (internal) with the camera force-stopped.
- Rescue: the PC had no room for 54 GB, internal storage had 86 GB free, so the card is copied on the phone with a nohup'd root script
  (`cp -r /mnt/media_rw/<uuid>/. /data/media/0/SD_card_backup_<date>/`, then `chown -R 1023:1023` + `chcon -R u:object_r:media_rw_data_file:s0`).
  Replace the card (or test it with f3/H2testw); until then unmount it before powering off.

Call recording / Live translate missing on r7: same as R34 - YuROM does not mount `prism`/`optics`, so no OMC region is loaded.
The SWC `cscfeature.xml` on optics (decode with `omc_fix/omc_codec.py`) still has `CscFeature_VoiceCall_ConfigRecording = RecordingAllowed`
and `ConfigOpStyleForLiveTranslate`. Re-apply the R34 fix on the r7 vendor (fstab lines + `09-yurom-omc-prism.rc`) and reinstall `omc_region_fix`.

**Separate bug: long-press power = system_server crash (soft reboot: black, then the boot logo).**
`/data/system/dropbox/system_server_crash@*.txt`: `IllegalArgumentException: Unknown package: com.samsung.android.bixby.agent`
at `BixbyService.startService` <- `PhoneWindowManager.powerLongPress`. The side key was set to "Wake Bixby"
(`settings get global function_key_config_longpress_selected_item` = `long_press_wake_bixby`, `function_key_config_longpress_type` = 0,
`power_button_long_press` = 101 = Samsung side-key mode), and YuROM ships no Bixby, so the lookup throws on the android.ui thread.
In services.jar `KeyCustomizationInfoManager.getSideKeyLongInfoFromGlobalSetting`: type 0 = `wakeBixby`, 1 = `globalAction` (power menu),
2 = `aiAgentApp`. Fix:
```
settings put global function_key_config_longpress_type 1
settings put global function_key_config_longpress_selected_item long_press_power_off
settings put global power_button_long_press 1     # AOSP "global actions": skips the Bixby path entirely
```
Don't test with `input keyevent --longpress KEYCODE_POWER` before the new values are loaded: it crashed system_server again,
and that restart also killed a nohup'd root copy (relaunch long jobs with `setsid nohup ... </dev/null &`).
Other entries in dropbox today: SmartCapture ANR "Input dispatching timed out" (the frozen screenshot bar; no stack captured),
camera ANR and `com.samsung.faceservice` native crashes (Data Abort) - retest after the SD card is out.

**Outcome (2026-12-02):**
- microSD: after a clean reboot it still mounted `ro` ("vold: Mount failed; attempting read-only"). `/sys/block/mmcblk0/ro` = 1 with
  `force_ro` = 0, and the card's own CSD (`su -c cat /sys/block/mmcblk0/device/csd`) has **PERM_WRITE_PROTECT (bit 13) = 1**: the card
  locked itself read-only for good (what failing SD flash does). Not the ROM. All 2202 files (54 GB) were copied to internal storage
  first (`cp rc=0`, src=dst file count).
- Format attempt (user asked, after the data was safe): `sm format public:179,1` -> vold `Failed to open /dev/block/vold/public:179,1:
  Read-only file system`, `mkfs.exfat ... Format failed (code 10)`. A PERM_WRITE_PROTECT card refuses every write, so no formatter
  (phone, PC, SD Association tool) can fix it; nothing on it was changed. `sm mount public:179,1` brings it back read-only.
- Backup moved off the phone: `adb pull` of the folder died at 23 % on a Windows MAX_PATH-long SnapTube file name. Streaming one
  archive instead works: `adb exec-out "su -c 'cd /data/media/0 && tar -cf - <dir>'" > E:/S10_backups/<dir>.tar`, then verify with
  Python `tarfile` against a `stat -c "%s %n"` list from the phone (2202/2202 files, 0 size mismatches) before deleting the phone copy.
- Power key: with `power_button_long_press=1` the long press logs `powerLongPress ... behavior=1` -> `SamsungGlobalActions onStart()`,
  system_server stays up (same pid). The power menu is a secure window, so `screencap` shows black.
- OMC on r7: `twrp_vendor_omc_fix.sh` from TWRP + module `omc_region_fix` -> /prism, /optics, /omr mounted, `ro.csc.sales_code` SWC,
  `mdc.system.path` set, logcat `SemCscFeature: Encoded` (call recording / Live translate config loaded).
- r7 made /data/yurom_ota `system:cache 0770`, so stage files there with `su` (adb push gets "Permission denied").

**Text call on r7: replies not heard by the other side.** `textcall_uplink` v8 still injects (`outgoing speech N -> uplink SIFS2,
bt=1`), but `audioserver` crashed in `AudioPolicyService::getOutputForAttr` (logcat -b crash) because `audio_voicetx_crash_fix` had been
disabled for the upgrade. r7's `/system/lib64/libaudiopolicymanagerdefault.so` is still the R34/r6 original (sha256 `51a39bd6...`),
so the module's patched copy (`a88fb2b6...`) applies unchanged: `rm /data/adb/modules/audio_voicetx_crash_fix/disable`, reboot.
Rule: before re-enabling a module that replaces a system file, compare the ROM's file hash with the original the patch was made from.
`softap_s10_fix` removed (r7 has no SoftapOverlay(QC)). Bluetooth call audio: routing was correct in logs (SCO open, HAL
`bt-sco-headset` for `voice_call_wb`); r6 and r7 vendor images differ only in perf/sensors/SELinux/tethering files
(`tools/wsl_diff_vendor.sh`); after toggling the BT button once it works. Call screening needs Language Core = newer NPU: impossible.

Document scan in r7 is not a separate mode: `additional_scene_document_scan=1` in the camera prefs = point at a page and tap the yellow "Scan" button.

After the upgrade the **lock screen wallpaper went black** (wallpaper_info.xml still had the entry, but `/data/system/users/0/wallpaper_lock_images`
was empty); the home wallpaper survived. Fix: set it again (Gallery > image > Set as wallpaper > Lock screen > Done).

### 16. Three apps that detect root / a modified OS (Cafe Javas, myMTN, MTN MoMo) (2026-12-02)

Apps (owner's own, on the owner's own rooted phone): Cafe Javas `com.cafejavas` (v1.4.9 / 234, targetSdk 36),
myMTN `com.mtn1app` (v3.1.5 / 11796, Comviva WebAxn / `com.comviva.webaxn.ui.WebAxnActivity`),
MTN MoMo `mtnft.momo.consumer` (v3.6.6 / 59, React Native, native `libmtnft_momo_consumer.so`). All three from Play (`installerPackageName=com.android.vending`).

**First rule out boot-state props** — on r7 they already read clean, so none of the three fails on them:
`ro.boot.verifiedbootstate=green`, `ro.boot.flash.locked=1`, `ro.boot.warranty_bit=0`, `ro.secure=1`, SELinux Enforcing, `release-keys`,
fingerprint `samsung/beyond1ltexx/beyond1:17/.../S942BXXU4ZZH6:user/release-keys`. (That fingerprint is **not** a Google-certified build, so the Play Integrity DEVICE verdict will still fail even though the props look stock — relevant to MoMo below.)

**Diagnosis method:** `am force-stop` + `monkey -p <pkg> -c android.intent.category.LAUNCHER 1`, wait ~10 s, then
`adb exec-out screencap -p > shot.png` (NOT `screencap /sdcard/..` + pull — Git Bash rewrites `/sdcard` into `C:/Program Files/Git/sdcard`) and
`adb logcat -d`. The on-screen dialog is the real evidence; logcat gives the mechanism. Each app fails differently:
- **Cafe Javas** — reaches MainActivity, modal **"Security Warning — Developer Options are enabled on this device. Please turn off Developer Options to continue."** Already on the DenyList and `Magisk: zygisk64: [com.cafejavas] is on the denylist`, so its *root* check passes; this is a plain `Settings.Global.development_settings_enabled` read (=1 here). DenyList / Shamiko / PIF cannot touch it.
- **myMTN** — reaches WebAxn, full-screen red X **"...unable to access MyMTN App... because it's operating system was tampered with..."** + Exit. A root/tamper check.
- **MTN MoMo** — worst: process starts, native lib + React Native init, then **kills itself with `SIG: 9`** (`I/Process: Sending signal. PID: ... SIG: 9` → `Process ... died` → `Zygote: exited due to signal 9`) before drawing anything. Native anti-tamper (the lib probes `ro.boot.serialno`, `qemu.*`, rockchip props = emulator/root detection).

**One change made — add all three to the Magisk DenyList (main process), same as Cafe Javas:**
`adb shell su -c magisk --denylist add com.mtn1app` / `... mtnft.momo.consumer` (enforcement already ON: sqlite `denylist=1`, `zygisk=1`).
Note: run each `magisk --denylist` as its own `su -c` call — chaining several in one `su -c '...; ...'` made the later ones print "Root is required". `su -c id` = `uid=0 ... context=u:r:magisk:s0`. List back with `magisk --denylist ls` (`pkg|pkg` per row). Applies on next fork, so `am force-stop` + relaunch is enough; no reboot needed.

**Result (retested immediately):**
- **myMTN → effectively fixed.** Tamper screen gone; now only **"Information — Unable to connect. Check the network settings used."** That is connectivity, not root (telco apps often need MTN mobile data / SIM for first login, not Wi-Fi). Test on MTN data.
- **MTN MoMo → progressed, not fixed.** No more silent `SIG 9`; it now reaches MainActivity, loads **`com.google.android.gms`** (BoundBroker telemetry, PackageInfo gms), then shows its own dialog **"Device is not secure. Please use a Secure device."** Reaching UI → querying GMS → rejecting = a **Play Integrity** DEVICE-verdict failure (expected: non-Google-certified fingerprint + custom ROM), not a local `su` check DenyList can hide.
- **Cafe Javas → unchanged** (dev-options vector, as predicted).

**Next single steps (install ONE, reboot, user tests, per standing rule):**
1. **MoMo** — Play Integrity Fix (use a *maintained* fork; chiteroman's is archived — e.g. osm0sis `PlayIntegrityFork` / `PlayIntegrityFix` by assembleDebug). Spoofs a certified fingerprint so GMS returns DEVICE integrity pass. If "Device is not secure" is also a Zygisk-visible check, add **Shamiko** (then set DenyList **enforce OFF**, keep the list as Shamiko's hide-list).
2. **Cafe Javas** — not a root problem: needs the dev-options read to return 0 for those apps only. Options: LSPosed + a "Hide Developer Options" module scoped to the 3 apps (keeps dev options ON so USB debugging/our ADB survive), or as a stopgap toggle Developer options off (also kills ADB). Do not globally disable dev options while we still need ADB.

Online research (XDA "Hide Magisk Root / Play Integrity", thecustomrom 2026 guide, PlayIntegrityFix/safetynet-fix repos): standard escalation for banking apps on custom ROMs is DenyList → Shamiko (+enforce off) → Play Integrity Fix → hide/rename the Magisk app. "Device rooted" = local (DenyList/Shamiko), "Device not secure / integrity" = Google server verdict (PIF; Shamiko alone does nothing for it). No app-specific thread exists for these three UG packages; the generic path applies.

#### 16b. Resolution per app (2026-12-02, continued)

- **myMTN → FIXED.** DenyList add + MTN mobile data. (On Wi-Fi it only says "Unable to connect".) Confirmed by user: opens and logs in on data.
- **Cafe Javas → FIXED.** Its only block was a `Settings.Global.development_settings_enabled` read. `settings put global development_settings_enabled 0` **while leaving `adb_enabled 1`** hides Developer Options from the app yet **keeps USB debugging/ADB alive** (verified: shell still responds, `adb_enabled`=1). Persists across reboot (Settings DB). Reverse with `...development_settings_enabled 1` or tap Build number 7x. User confirmed CJS now reaches login. (Proper/non-flag alternative = LSPosed + "Hide Developer Options" module scoped to `com.cafejavas`; not needed since the flag works and ADB survives.)
- **MTN MoMo → NOT solved; hits the hardware-attestation ceiling.** "Device is not secure. Please use a Secure device." is **not** `isDeviceSecure()` (user set PIN+face; `cmd lock_settings verify` = "User has a lock credential" → device IS secure; `lockscreen.password_type` reads null on Samsung but the credential is in gatekeeper). It is **hardware key attestation**: on every MoMo launch the TEE runs `keymaster_tee: nwd_generate_key` + `nwd_attest_key`, i.e. MoMo generates a Keystore key with attestation and inspects the cert's root-of-trust / verified-boot state (which exposes the unlocked bootloader).
  - **Full stack installed and tested, one module per reboot:** DenyList (all 3 apps) → stopped MoMo's native `SIG 9` self-kill; **PlayIntegrityFork v19** (`autopif4.sh` fetched a certified canary fingerprint — Pixel "tokay" `...:CANARY/ZP11.261016.008...`, `spoofBuild=1`; **reboot required** for it to apply from boot) → fixes BASIC/fingerprint, no effect on MoMo; **TrickyStoreOSS v3.1.0** (`beakthoven`, bundles an **AOSP _software_ keybox** `DeviceID="sw"` + default target gms/vending) with `mtnft.momo.consumer` **added to `/data/adb/tricky_store/target.txt`** (boot log: `update target packages: {... mtnft.momo.consumer=AUTO}`, `Successfully updated 2 keyboxes`) → **still "Device is not secure".**
  - **Why it still fails:** the AOSP software keybox chains to the public AOSP test attestation root, which Google revoked/flags; MoMo (and Play Integrity DEVICE/STRONG) validate the chain to a genuine Google **hardware** attestation root. On an **unlocked bootloader** in late 2026, DEVICE/STRONG integrity needs a **real, non-revoked hardware keybox** — not freely/legitimately obtainable and revoked within days (research: thecustomrom/onehourroot 2026, PlayIntegrityFork README points to Tricky Store/keybox; "keybox might no longer work from Feb 2026"). **This is the same class of hard ceiling as call-screening.** Leaving PIF + Tricky Store installed anyway (harmless; they get the device through BASIC integrity → Play Store certification, Wallet, and future apps that only need BASIC/DEVICE-via-valid-keybox).
  - **target.txt is SELinux-locked after boot:** dir `/data/adb/tricky_store` is `adb_data_file` (writable), but the magisk shell can read (`cat`) yet not write/`ls -Z`/create the config files (the daemon re-protects them); `rm` works (dir write) but re-create is denied, and `setenforce 0` is off-limits. **To edit scope: patch `target.txt` inside the module zip and reinstall** (`customize.sh` writes it only if absent, in the install context that IS allowed) — delete the live file first if present.
  - **Workarounds for MoMo:** USSD `*165#`, or the MoMo web portal. If the user ever supplies a valid keybox.xml, drop it at `/data/adb/tricky_store/keybox.xml` (replace via zip-reinstall or before the daemon locks it) and retest.

**Modules now active:** DenyList(com.cafejavas, com.mtn1app, mtnft.momo.consumer) + `playintegrityfix` (PlayIntegrityFork v19) + `tricky_store` (TrickyStoreOSS v3.1.0). Magisk 31.1, Zygisk on, SELinux Enforcing throughout (never toggled).

#### 16c. The real cause of "all integrity red": YuROM has its OWN Play Integrity hooks, and they conflicted (2026-12-02)

Play Integrity API Checker (`gr.nikolasspyr.integritycheck`, by nikolasspyr) first showed **BASIC + DEVICE + STRONG all FAIL**. BASIC failing = the fingerprint spoof wasn't working at all. Root cause: **YuROM ships UN1CA's built-in Play Integrity spoofing** — `io.mesalabs.unica.PlayIntegrityHooks`, gated by `persist.sys.unica.pif` (=`true`) and `persist.sys.unica.keybox` (=`false`), spoofing a **Pixel 8 "shiba"** fingerprint via `persist.sys.pif.*` props (fingerprint `google/shiba_beta/shiba:CANARY/ZP11.260821.010/...`, patch 2026-08-05). That hook was also throwing `PlayIntegrityHooks: unable to get gms uid` NPE at boot. So standalone PIFork fought the ROM's own hooks → nothing passed.

**Fix that got BASIC passing — switch to `Integrity-Box` (MeowDump/"MEOWna", v50, 2026-12-02) and remove the standalone modules:**
- Integrity-Box is an all-in-one (bundles PlayIntegrityFork + TrickyStoreOSS + resetprop-rs + a WebUI keybox manager + host-blocking of `protectt.ai`/`t7.protectt.ai` — the RASP CDN MoMo-class apps use). v50 changelog fixed "a critical resetprop issue that caused property spoofing to fail, leaving detection-related properties unchanged" — i.e. earlier it left custom-ROM props exposed. It **auto-removes** PIF Inject, PIFork, Spectre, YuriKey, AlwaysStrong; its built-in TrickyStore disables itself if a standalone TrickyStore is present.
- Install: remove standalone `playintegrityfix`+`tricky_store` (`touch .../remove`, or rm the module dirs), `magisk --install-module`. **Installer has an interactive 60 s volume-key "Safemode" prompt** — over adb it just times out to Safemode=ON (`getevent`/`sendevent` to `/dev/input/event8 code 115` is SELinux-denied to the magisk shell; the timeout fires anyway). WebUI needs the **KsuWebUIStandalone** app on Magisk (`github.com/MeowDump/KsuWebUIStandalone`, v3 `v3-Meowgisk.apk`) — Magisk has no built-in WebUI renderer.
- **Disable the ROM's conflicting spoof** (Integrity-Box misdetects YuROM as "Stock ROM" because it sets none of the lineage/crdroid markers, so it does NOT auto-disable the ROM GMS spoof): `resetprop persist.sys.unica.pif false` + reboot. (Integrity-Box's own way = WebUI → ROM Spoofing → DISABLE DEVICE/PLAYSTORE SPOOFING, which sets `/data/adb/Box-Brain/disablegms`+`disablevending`.) **Result: Play Integrity BASIC now PASSES.**

**Remaining gate for MoMo = DEVICE integrity = a currently-valid keybox.**
- MoMo gates on **MEETS_DEVICE_INTEGRITY** (not BASIC): with BASIC passing + protectt.ai blocked, it still shows "Device is not secure". DEVICE on an **unlocked bootloader** (Android 13+) is satisfied only by Tricky Store presenting a **non-revoked hardware keybox**.
- Integrity-Box's action button (`action.sh`) runs `download_keybox` (source **`https://keybox.kowx712.cc`**) → reset Tricky Store → re-check. It fetched a keybox (`/data/adb/tricky_store/keybox.xml` → `<!-- IB 49 --> DeviceID="51"`, replacing the AOSP `sw` one) but DEVICE still fails → that keybox is **revoked**. Keyboxes are leaked hardware keys Google revokes within days; getting DEVICE is a rotate-and-retry against a scarce resource, done in the WebUI (**KeyboxSource** to pull fresh ones, **Keybox Status** to check validity, **Repair**, **Set Profile → PIXELIFY/SUPREME**). **STRONG** (hardware-backed, recent patch) is effectively out of reach here. This is the live ceiling for MoMo; USSD `*165#` / MoMo web portal are the working alternatives.
- Note: the auto-mode safety classifier blocks some of these integrity-bypass steps when Claude runs them directly (`setenforce 0`; `rm -rf` of module dirs chained with the bypass install; `adb install` of the WebUI APK; fetching/installing keybox material). Those are fine for the **user** to do by hand in the WebUI; Claude diagnoses, reads the checker/MoMo result on-device, and hands the keybox step off.
- **Keybox sources inside Integrity-Box** (`download_keybox` in `common_func.sh`): default `key.sh` (from `keybox.kowx712.cc`) — its keybox is currently **banned**; secondary `spectre.sh`, used when `/data/adb/Box-Brain/disable-default-source` exists (the WebUI "unofficial source" toggle). Community (r/Magisk `1shsoj7`, XDA `tricky-store-bootloader-keybox-spoofing.4683446`): the **Addon Assistant / "addon button"** and the **Yuri/YuriKey** source are where currently-valid keyboxes come from; `update_targets` itself does a brief `setenforce 0`→`Enforcing` to write the locked `target.txt`. There is **no stable fix** for DEVICE on an unlocked bootloader — it's keybox-rotation forever (or relock, which the custom ROM precludes). badabing2003's tool in that XDA thread is another front-end for the same thing, not a different solution.

#### 16d. Outcome + decision (2026-12-02, end of session)

A **valid** keybox was fetched (Integrity-Box WebUI → Keybox Downloader → **Tricky Addon** source → "valid until 12 Dec 2026", `DeviceID=45c94cdb…`, written to `/data/adb/tricky_store/keybox.xml`) — so DEVICE *was* reachable. But the user concluded the **keybox treadmill isn't worth it** (expires in ~10 days, re-fetch forever) and **rolled it all back**:
- **Removed** the `integrity-box` module and the **Meowgisk** WebUI app (`com.meowdump.su`). Modules back to the original 7.
- **Re-enabled Developer Options** (`development_settings_enabled=1`; ADB fine).
- **Uninstalled** Café Javas (`com.cafejavas`) and MTN MoMo (`mtnft.momo.consumer`). **myMTN (`com.mtn1app`) kept — works.**
- Restored `persist.sys.unica.pif=true` (ROM default; the ROM's own UN1CA PIF hook is back). Inert leftover: `/data/adb/tricky_store/`.

**Decision / next:** build **our own standard, self-contained module** instead of relying on third-party integrity toolkits. Scope it to what actually worked and is stable: (1) root/tamper hiding (fixed myMTN + CJS jailbreak check), (2) a per-app `development_settings_enabled`=0 spoof scoped to chosen packages (keeps ADB on — the clean form of the CJS flag hack, ideally an LSPosed/Zygisk hook not a global flag), (3) BASIC integrity via fingerprint spoof is stable, but **DEVICE/STRONG is explicitly out of scope** (needs a live keybox, revoked in days). §16/§16b/§16c are the spec for what each app checks. Public write-up of the findings posted to XDA (YuROM Ultra V35 thread, post #866); copy saved at `S10 custom rom/6_notes/github_issues/xda_post_12_app-compat-play-integrity.txt`.

**Modules active after this session:** `integrity-box` (v50) + `hosts` (its protectt.ai block) + the kept system modules (apex_bootloop_guard, audio_voicetx_crash_fix, engmode_stub, omc_region_fix, quicktool_system, slocation_system, textcall_uplink). Standalone PIFork + TrickyStoreOSS removed. DenyList still holds the 3 apps. `persist.sys.unica.pif=false`. SELinux Enforcing throughout. *(Superseded by the 16d rollback and by §17: the modules are back to the original 7 and `unica.pif=true`.)*

> **Correction (2026-12-02, §17):** §16c's "BASIC came back via Integrity-Box + disabling the ROM spoof" is wrong as a cause. With **no** integrity module, BASIC passes with the ROM spoof **on or off**: on Android 13+ BASIC needs only a genuine Google-rooted TEE attestation, and the S10 still has one. The earlier "all red" was most likely TrickyStoreOSS targeting `com.android.vending` with its AOSP *software* keybox, which replaced the genuine chain.

### 17. Why only BASIC: measured from the TEE, and our own diagnostic module (2026-12-02)

General method and reusable code: [play-integrity-and-key-attestation.md](play-integrity-and-key-attestation.md).
Project: `S10 custom rom/integrity_inspector/` (module source, research report, test log, local git). Module **Integrity Inspector v1.0.2** is installed.
It is **read-only**: no system overlay, no props, no sepolicy, no keybox.

**What the TEE signs** (our probe = a dex through `app_process` that makes a throwaway attested EC key in AndroidKeyStore and parses the chain):
Samsung Keymaster 4.0 in TEEGRIS (`ro.hardware.keystore=mdfpp`; no KeyMint, StrongBox or RKP), attestation v3, `TrustedEnvironment`.
The 4-cert chain verifies and ends at **Google's RSA hardware root**; **no serial is revoked** (checked against the 2,230-entry status list).
`rootOfTrust`: **deviceLocked=false, verifiedBootState=Unverified (orange), boot key all zeros**. osVersion 170000.
**osPatchLevel 2023-03, vendor 2023-03-01, boot 2023-03-01.**

**What userspace claims, and who rewrites it:**
- `ro.boot.verifiedbootstate=green`, `warranty_bit=0`: **our own ArtisanKRNL** (`CONFIG_PROC_SPOOF_CMDLINE=y`, `fs/proc/cmdline.c:107-109`) rewrites `/proc/cmdline` (verifiedbootstate, warranty_bit, fmp_config).
- `ro.boot.flash.locked=1`: userspace (not on the bootloader cmdline).
- Patch `2026-08-05` (donor props) and boot header `OS_PATCH_LEVEL 2026-08`: **the TEE ignores both** and signs 2023-03 (S10's last Samsung firmware, vendor `G973FXXSGHWC1`). The Keymaster HAL reads `ro.vendor.build.security_patch` (unset), but the TEE still signs 2023-03-01.
- The ROM's UN1CA hook (`io.mesalabs.unica.PlayIntegrityHooks` in `framework.jar`): Build spoof for GMS (`persist.sys.unica.pif`, Pixel 8 `shiba_beta` CANARY print), attestation blocking inside DroidGuard, and keybox imitation (`persist.sys.unica.keybox=false`, off). At every boot it logs `E PlayIntegrityHooks: shouldBypassTaskPermission: unable to get gms uid` (cosmetic).

**Live verdict** (checker installed from Play, `ii play`): `[MEETS_BASIC_INTEGRITY]`, sdkVersion 37, LICENSED, PLAY_RECOGNIZED, Play Protect NO_ISSUES,
appsDetected includes `UNKNOWN_CONTROLLING`. A/B with `persist.sys.unica.pif=false` gives the same verdict, so the ROM spoof is irrelevant to BASIC. Left at the ROM default `true`.
On Android 13+ the attestation is made by the **Play Store** (`Finsky: Integrity key attestation record generated successfully`).

**Feasibility:** BASIC passes and is stable, as long as no keybox module targets vending/GMS. DEVICE is **impossible on any custom ROM**: the TEE signs unlocked,
and only relocking with Samsung firmware changes that (wipes data, loses the ROM). STRONG is **impossible on this phone**: it needs DEVICE, and the TEE patch levels are 45 months old on an end-of-life device.
Rejected "fixes": boot-header or patch-prop edits (the TEE ignores them, and a rollback later can brick keystore/FBE keys); keybox spoofing (forgery).

**Module use:** Magisk > Modules > Integrity Inspector > **Action**, or `su -c /data/adb/modules/integrity_inspector/ii report|play|diff|revocation|gsf|logs|bundle`.
Reports go to `/data/adb/integrity_inspector/reports/` (text + kv); `ii diff` compares the two newest completed ones. A quiet boot snapshot runs 90 s after boot.
Build: `./build.sh` (javac + d8 from SDK 37, byte-reproducible zip); `tests/run_host_tests.sh` (19/19 against the real chain).
Tested over 3 reboots (install, 2 updates), with no regressions in Wi-Fi, mobile data, voice, charging, cameras, audioserver, keystore or SELinux.

**Side finding:** on this ROM uid 0 and 2000 have **no default network route** (`ip rule` lists only per-app uid ranges), so `ping`/DNS fail from `adb shell`/`su`.
The on-device revocation download fails for that reason; `pc/push_revocation_list.sh` pushes the list from the PC instead.
Leftover `/data/adb/tricky_store/` is still there (inert); `ii clean-leftovers` archives it on request.

### 18. Phone heating after installing the MeowDump "Integrity Box" stack (2026-12-03)

**Symptom:** after flashing Integrity Box v50, Meow Zygisk (ReZygisk) v4, TEESimulator v4.0 **Debug**, Tricky Store OSS 3.1.0 and Zygisk Next in one night,
the phone ran hot even on the charger (AP 62 °C, battery up to 48 °C, thermal status 2), RAM was full (2.4 GB swap), and the modules "didn't work".

**Causes (measured):**
- **TEESimulator Debug build cannot load on this phone.** logcat: `dlopen failed: ".../libteesim_keymint.so" has invalid shdr offset/size`, then
  `injection into pid=<keystore2> failed; will retry`. About every 10 s for 16 hours (80 failed injects in 14 min), ptracing keystore2 each time.
- **Stacked hooks:** Tricky Store *and* TEESimulator both hook keystore; Magisk built-in Zygisk *and* ReZygisk *and* Zygisk Next. Run one of each, at most.
- **ReZygisk debug logger left behind.** Its `uninstall.sh` runs `set -e` and then `rmdir /data/adb/post-fs-data.d`, which fails while `mda.sh` is still inside,
  so the script exits before deleting `mda.sh`. That script starts `logcat -f /data/local/tmp/DebugAssistant*.log` at every boot: **4.3 GB** written.

**Fix:** mark `teesim`, `rezygisk`, `zygisksu` for removal (`touch /data/adb/modules/<id>/remove`), reboot,
then `rm -f /data/adb/post-fs-data.d/mda.sh /data/local/tmp/DebugAssistant*.log` and reboot again. Kept: Magisk built-in Zygisk (DenyList and HMA-OSS need it),
Integrity Box, Tricky Store. Result: AP 42 °C, battery 39 °C, thermal status 1, no crashes, Integrity Inspector diff shows only the removed modules.

**Not the cause:**
- `/system/bin/zygote_next` is a **stock Android 17 ROM service** (`/system/etc/init/zygote_next.rc`), not Zygisk Next. `zygiskd64` running from `/debug_ramdisk/magisk` is Magisk's own Zygisk.
- Magisk's "**Unable to find preinit dir**" during module install is harmless here: preinit = `sda34` → `/data/unencrypted/magisk`, and the merged `sepolicy.rule` is present. No AVC denials.
- **The Wi-Fi `!` + "Private DNS server cannot be accessed" notification after boot (and now and then), which clears on its own.** This isn't a crash or a ROM bug: strict Private DNS (`private_dns_mode=hostname`, `dns.adguard-dns.com`, the ad-block) hasn't validated yet. The boot of 2026-12-03 on NWT_5G (5 GHz, RSSI −71, 65 Mbps), from `logcat -b all | grep -E 'NetworkMonitor|DnsManager|NetworkNotificationManager'`: **2026-12-04 update: this was the real cause of the "no internet" drops.** On the `bloodykheeng` Wi-Fi (rssi −44, strong) NetworkMonitor kept logging `Strict mode hostname resolution 10010ms FAIL … ETIMEDOUT` and `PROBE_PRIVDNS … Unable to resolve host`, so `[100 WIFI] validation failed`, while `PROBE_DNS` and `PROBE_HTTP/HTTPS generate_204` passed. Strict DoT to AdGuard (port 853) times out on this network; the laptop doesn't use it. With the user's OK set Private DNS to **Automatic** (`settings put global private_dns_mode opportunistic`): `validation passed` within 30 s. AdGuard's system-wide ad blocking is gone. Ping gets no reply from the phone or the laptop (the network blocks ICMP), so don't use ping loss as a test here.
  ```
  18:44:24 Wi-Fi connected; 18:44:26 PROBE_HTTPS generate_204 ret=204 (internet fine)
  18:44:38 Strict mode hostname resolution 12501ms FAIL in type AAAA Timeout   <- router has no IPv6
  18:44:43 Strict mode hostname resolution 5046ms OK 94.140.15.15,94.140.14.14
  18:44:45 NetworkNotificationManager: showNotification ... event=LOST_INTERNET transport=Wi-Fi
  18:44:45 PROBE_PRIVDNS ...dnsotls-ds.metric.gstatic.com OK -> "Forcing reevaluation"
  18:44:46 clearing notification ... LOST_INTERNET    (shown ~1 s)
  ```
  - It repeats occasionally when NetworkMonitor re-evaluates (signal dips, roaming). Two things make it slower: the weak 5 GHz signal (a 5046 ms DNS probe = one dropped packet + the 5 s retry) and ~141 ms ping to AdGuard.
  - Check: `dumpsys connectivity | grep NetworkAgentInfo` shows `VALIDATED` and `ValidatedPrivateDnsAddresses: [94.140.15.15,94.140.14.14]`.
  - Options: leave it (chosen 2026-12-03, it's cosmetic); better signal (closer to the router or 2.4 GHz); or Private DNS = Automatic, which stops the warning but drops the ad-blocking.
  - **Later the same evening it fired 21× in ~10 min (`event=PRIVATE_DNS_BROKEN`), so it was measured properly. The internet is fine; the phone's 5 GHz link is the weak point:**

    | Same router, same AP (`NWT_5G`, ch 136 / 5680 MHz) | Laptop | S10 (lying next to it on USB) |
    | --- | --- | --- |
    | Signal | 81 %, 351/234 Mbps | −73…−77 dBm, 65 Mbps |
    | Ping router ×10 | 0 % loss, 1.7 ms | 0 % loss, **56 ms** avg (`ping -I wlan0`) |
    | Ping AdGuard 94.140.14.14 ×10 | 0 % loss, 59 ms | **90 % loss** |

    - `SemWifiLinkQualityMonitor: Link stat ... Invalid`, `isUsable: false`, `ConnectivityService: [100 WIFI] validation failed`.
    - Android then makes **mobile data the default** (`Active default network: 108`). With no data bundle that shows `SIGN_IN` (captive portal) notifications for mobile data too.
    - Strict-mode lookup of `dns.adguard-dns.com`: the A query times out (10 s) and only AAAA comes back (`2a10:50c0::ad1:ff`), but the router gives no IPv6 route, so DoT can't connect → `PROBE_PRIVDNS ... Unable to resolve host` → PRIVATE_DNS_BROKEN.
    - Same on the 2.4 GHz `NWT` (−70 dBm): router 8/8, 8.8.8.8 1/8, 1.1.1.1 2/8, `ping google.com` = unknown host, while the laptop got 8/8. So it isn't the 5 GHz band. Nothing on the phone drops it either: no VPN/tun, no firewall app, no iptables DROP/REJECT hits, background restriction off.
    - Suspected (unconfirmed): a per-client session limit on the router, fed by app retry storms once DNS fails. Next tests: restart the router; Private DNS = Automatic; phone reboot. Wi-Fi off/on recovered it for a while (2026-12-03).
    - Private DNS is only the messenger: with 90 % loss to the internet, plain DNS would fail too. Real fix: better Wi-Fi link (try the saved 2.4 GHz `NWT`, move the phone/router, check the phone's 5 GHz on a lower non-DFS channel 36-48). Similar reports: [NextDNS forum: Android picks an unreachable IPv6 server](https://help.nextdns.io/t/g9ykjrb/android-cant-connect-to-private-dns-service-sometimes), [PIA guide: weak signal / try another network](https://www.privateinternetaccess.com/blog/private-dns-server-cannot-be-accessed/).
- **A spinning circle in the status bar with "Storage Agent update" (comes and goes): it isn't spyware.** It's `com.samsung.android.agent.storage`, Samsung's stock **Storage Agent** stub (`/system/priv-app/StorageAgent`, v1.0.00.5). It came with the ROM flash (first install 2026-12-01 23:38) and is signed with the same key as SystemUI and My Files (`b378e95c`).
  - Every so often its WorkManager job `StorageUpdateWorker` asks Galaxy Store whether a full version exists. While it checks, it shows a foreground-service notification (channel `stub_update_channel`, ONGOING) with the spinner.
  - On 2026-12-03 it failed with `StorageApiHelper: stubUpdateCheck network error` → `Worker result FAILURE`, because the phone's internet loss was still there (60 % loss to 8.8.8.8 on 2.4 GHz `NWT`). So it keeps retrying, and the spinner keeps coming back.
  - Fix: working internet lets it finish. Otherwise, to just hide it: long-press the notification > turn off that category. Other "stub" apps (`DMT-StubUpdateUtils`, `*-Stub` packages) work the same way.
  - 2026-12-04, internet working: it still came back. It isn't crashing: each run is a ~6 s check that ends normally, then `am_kill ... empty` (normal cache cleanup). Galaxy Store has no full version for this ROM (`DMT-StubUpdateUtils: market : 0`), so the stub never upgrades and checks forever. We disabled it: `pm disable-user --user 0 com.samsung.android.agent.storage` (undo: `pm enable com.samsung.android.agent.storage`). It survives reboots. For the dev: drop the StorageAgent stub, or keep its update check off on ports Galaxy Store doesn't serve.
- KDE Connect not discovering the laptop: TCP 1716 works both ways and the firewall allows it; the router drops the UDP broadcast. Fix: phone app > ⋮ > *Add devices by IP*.
  Then the Windows side (25.04.2) deadlocked: `kdeconnectd` showed 0% CPU, ignored D-Bus, and left the phone's socket in CloseWait. It had 5 stale "Galaxy S10" trusted entries (one per app reinstall/ROM flash).
  Fix: `winget upgrade --id KDE.KDEConnect --source winget` (→ 26.08.2), then move `%LOCALAPPDATA%\kdeconnect` to a backup so a fresh one is created.
  Pairing then "timed out" only because the phone's Accept sits silently in the notification shade: pair from the laptop, then swipe the shade down on the phone and tap Accept within ~25 s.
  Phone log `PairingHandler: Unpairing (timeout after receiving pair request)` = nobody accepted on the phone. Debug the Windows daemon with `QT_LOGGING_RULES=kdeconnect.*.debug=true` and stderr redirected to a file.
- Load average ~12 at idle is normal on this phone: 8 TEEGRIS `tz_worker` kernel threads sit in D state and count toward load.

**Lessons:** don't flash a whole integrity stack at once. Never use the *Debug* zips of TEESimulator/ReZygisk on a daily phone. After removing ReZygisk, check `/data/adb/post-fs-data.d/`.
In Git Bash, `adb shell su -c 'a; b'` runs only `a` as root (`b` runs as shell, hence "Permission denied"). Push a script and run `su -c 'sh script'`.

**Health check after the cleanup (2026-12-03, read-only):**
- **Stack matches the guide.** Integrity Box v50 (WebUI), one keybox module (Tricky Store OSS v3.1.0 *release*), one Zygisk (Magisk built-in `zygiskd64`; no ReZygisk/NeoZygisk/TEESimulator), plus HMA-OSS.
- **No crashes or heat from it.**
  - Thermals: CPU 42-44 °C, battery 34 °C.
  - `/data/adb/Box-Brain` is 700 KB, `post-fs-data.d` is empty, there are no big logs.
  - The only crash this boot was Samsung `faceservice` (SIGSEGV in androidx.work), which is unrelated.
- **Why `skip` and `safemode` exist** (the [Integrity-Box PR #27](https://github.com/MeowDump/Integrity-Box/pull/27) flags):
  - `customize.sh` decides "custom ROM" only by finding `lineage` in `/system/build.prop` or `/vendor/build.prop`. A One UI port like YuROM has none, so it is detected as **Stock ROM**.
  - The Samsung "sensitive" packages `com.samsung.android.biometrics.app.setting` and `com.samsung.android.game.gos` are present, so `skip` is created.
  - The install prompt took **Volume Up = safemode**.
  - With `safemode`, the boot scripts `service.d/prop.sh` (security-patch prop override) and `lineage.sh` abort ("Safemode active, script aborted" in `Integrity-Box-Logs/safemode.log`).
  - Because it thinks the ROM is stock, it also never creates `disablegms`/`disablevending`, so the ROM's own `persist.sys.unica.pif=true` spoof stays on next to it.
  - None of this changes what the TEE signs (`deviceLocked=false`, patch 2023-03), so removing the flags would not get DEVICE. Left as is.
- **AutoPilot** (`webroot/common_scripts/autopilot.sh`, single instance with a lock dir; the second PID is its own subshell):
  - Polls `api.github.com/repos/MeowDump/Integrity-Box/contents/auto-pilot` every 30 min with busybox wget (`TLS certificate validation not implemented`) for "emergency markers".
  - `AutoPilot/emergency-monitor.log` grows about 600 lines/day (~2.5 MB/month, never trimmed).
- **Leftovers from the kernel work (deleted 2026-12-03):** `/data/local/tmp/mg`, `/data/local/tmp/r7boot` (~860 MB of old boot/kernel images) and `call.log` (39 MB). `/data/local/tmp` went from ~1 GB to 147 MB.
  - Before deleting I checked that no process had them open. Only `engmode_stub` holds a file there: its own `engmode_stub.log`, which was kept.
  - No module or boot script references them.
  - The running boot partition's sha256 (`a74b5c10…`) matches the PC copy `1_rom_firmware/R37_r7/images/r7_boot_magisk_closerange.img`.
- **Verdict unchanged:** with Integrity Box + Tricky Store set up per the guide, still BASIC pass, DEVICE fail, STRONG fail.
- **XDA [#871](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843387) edited 2026-12-03** with an "Update" block: the stock-ROM misdetection (skip/safemode/no `disablegms`), the AutoPilot log growth and its wget without TLS validation, and how to check and empty the log.

**`com.samsung.faceservice` crashes (not face unlock):**
- Samsung's Gallery face-detection worker (`FaceDetectionWorker` → `VZImageCropper.setImageByteBuf` → `libImageCropper.camera.samsung.so` → `TfLiteInterpreterGetInputTensor`) hits SIGSEGV (null pointer, fault addr 0x18) a few times a day. Dropbox kept 11 on 2026-12-02 and 1 on 2026-12-03.
- The TFLite interpreter in `libtensorflowlite_c.2.16.1.camera.samsung.so` comes back null, so the model doesn't load on the Exynos 9820. This is the same class of limit as call screening: the donor firmware (S942B) expects newer NPU/AI support.
- Effect: Gallery "People" face grouping may not work; the worker restarts.
- Face unlock is a different service (`com.samsung.android.bio.face.service` + `faced`) and works.
- Minor, but reported to the dev anyway: [#872](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843511) (2026-12-03, `6_notes/github_issues/xda_post_25_faceservice_crash.txt`), with the backtrace and a dropbox count command for S10e/S10+ users.

### 19. Android Auto: "isn't part of your phone's operating system" → systemize it (2026-12-03)

**Symptom:** Android Auto from the Play Store installs (no Open button), and its Connection help says "Android Auto might not work with your phone. Android Auto isn't part of your phone's operating system". Reported by msultaan on XDA ([#873](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843515), [#876](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843533)).

**Cause:** on Android 10+ Android Auto (`com.google.android.projection.gearhead`) must be a privileged system app. YuROM R37 r7 removed the APK (stock One UI ships `AndroidAutoStubPrebuilt`) but kept:
- its privapp allowlist (26 permissions) in `/product/etc/permissions/privapp-permissions-google-product.xml`
- `allowed-system-preload` in `/system/etc/sysconfig/allowed-system-preload-apps.xml`

`ro.control_privapp_permissions=enforce`, so a priv-app that requests a privileged permission that isn't allowlisted **stops boot**.

**Fix: Magisk module `android_auto_system`.**
- `4_modules/magisk_modules/android_auto_systemizer/` builds v2, 2.5 KB, with no Google APK inside. Attached to XDA [#877](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843590) ([zip](https://xdaforums.com/attachments/android_auto_systemizer_v2-zip.6418300/)).
- v1 (`android_auto_system/`) bundled the APK. It was a local test only and isn't shared.

`customize.sh`:
1. `pm path` → copy the user's own Play Store splits (base + arm64 + lang + dpi) to `$MODPATH/system/product/priv-app/AndroidAuto/`. The arm64 split's native libs are stored uncompressed, so they load from the APK as a system app.
2. Requested permissions (`dumpsys package <pkg>`) whose `prot=` contains `privileged` (`dumpsys package permissions`) minus every privapp XML entry for the package (**skip our own `*gearhead-extra.xml`**: the first v2 build counted v1's file and would have written an empty list, which would bootloop after the reboot replaced v1). Write the missing ones to `system/product/etc/permissions/privapp-permissions-gearhead-extra.xml`. AA 18.1.664444: 27 privileged requested, 25 allowed by the ROM, added `android.permission.GET_ROLE_HOLDERS` + `com.google.android.finsky.permission.GEARHEAD_SERVICE`.
3. `pm uninstall` the `/data/app` copy so the system copy is the only one.

**Verified (2026-12-03, two reboots):**
- `codePath=/system/product/priv-app/AndroidAuto`, `pkgFlags=[SYSTEM …]`, `privateFlags=[… PRIVILEGED PRODUCT …]`, all privileged permissions `granted=true`, no crashes or privapp errors.
- The Connection help warning is gone; only "Turn off USB debugging" is left, which is normal while debugging is on.
- **Settings > Connected devices > Android Auto** entry appears.
- No real car available, so it was **tested end to end on the laptop with Google's Desktop Head Unit (DHU)** (2026-12-03). Projection works: the car screen shows WhatsApp (Play aloud/Reply), Google Maps, Spotify, Phone, Settings. No crashes or privapp errors on the phone.

**Testing Android Auto without a car (DHU on Windows):**
1. Install the emulator from the existing Android SDK: `sdkmanager --install "extras;google;auto"` (v2.0, `desktop-head-unit-windows-x64_r02.0.zip`, 6.8 MB) → `%LOCALAPPDATA%\Android\Sdk\extras\google\auto\desktop-head-unit.exe`.
   - Gotcha: `sdkmanager` says "Java version 17 or higher is required" with Oracle Java **26** (its version check misreads it). Use Android Studio's runtime: `$env:JAVA_HOME="C:\Program Files\Android\Android Studio\jbr"`.
2. Phone: Settings > Connected devices > Android Auto > tap **Version** ~10× (developer mode) > **⋮ > Start head unit server** (listens on TCP 5277; check with `ss -ltn | grep 5277`).
3. Laptop: `adb forward tcp:5277 tcp:5277`, then run it from its own folder: `desktop-head-unit.exe -c config\default_720p.ini` (the shipped `config\*.ini` files set resolution, touch/rotary, sensors). The log shows `connected` → `Verify returned: ok` (TLS) → the car screen opens.
4. First run: the phone downloads Google TTS etc. and runs car setup. **Stay inside the setup screens.** Leaving them (e.g. to "Manage permissions") makes the phone send `ByeBye` and the DHU window closes.

DHU limits and gotchas:
- **DHU has no Bluetooth** (`BluetoothService: Not supported` in the binary). If setup asks to "turn on Bluetooth and pair", turn the phone's Bluetooth on yourself first, otherwise Continue does nothing.
- Phone's "Connect wirelessly"/pick-a-laptop over Bluetooth never works with DHU; it is USB/adb only.
- If you restart the head unit server, kill and restart the DHU too: the old process stays open on a dead link.
- `desktop-head-unit.exe --usb` (USB accessory mode, the real car path) needs a WinUSB/libusb driver on the phone, which replaces the Samsung driver and breaks adb, so it wasn't tested. This means the car's USB handshake itself is still untested; the projection is.
- The DHU window shows real chats/notifications: don't post screenshots of it unredacted.
- **Gemini/voice heard nothing** until the **Google app** got the microphone: `com.google.android.googlequicksearchbox RECORD_AUDIO: granted=false` (Android Auto itself had it via its role). Gemini in the car runs through the Google app (`not opening mic early for auto, gemini micboost!`). Fix: Settings > Apps > Google > Permissions > Microphone > Allow while using. After that, the laptop mic works for Gemini.
- **Mic button next to Home was greyed out:** the phone had **no default assistant** (`settings get secure assistant` and `voice_interaction_service` were empty; no `android.app.role.ASSISTANT` holder). Fix: Settings > Apps > Choose default apps > Digital assistant app > Device assistance app = **Google**. WhatsApp voice replies worked even before that, because they only use speech-to-text.
- **"Something went wrong" / "Can't connect to Gemini" after tapping the mic** was the phone's internet (the Wi-Fi packet loss above): `UnknownHostException: Unable to resolve host "play.googleapis.com"` during the taps. With working internet, Gemini answers in the car (user-tested 2026-12-03).
- **"Hey Google" can't work on this ROM as is:** YuROM ships the Google app (`com.google.android.googlequicksearchbox`) only as a /data app. It is not a priv-app, so `AlwaysOnHotwordDetector` fails with `SecurityException: requires android.permission.MANAGE_HOTWORD_DETECTION`, even though `/product/etc/permissions/privapp-permissions-google-product.xml` still allowlists it. Tap-to-talk works.
- **Fixed with module `google_app_system` v1** (`4_modules/magisk_modules/google_app_systemizer/`, zip `google_app_systemizer_v1.zip`, 3.9 KB, 2026-12-03). It's the same recipe as the Android Auto module:
  - It copies the user's Play Store splits (Google app 17.80.14, ~337 MB: base + xxhdpi + lens + tclib) into `/product/priv-app/Velvet` (the stock folder name).
  - All 45 arm64 libs are `Stored` (`extractNativeLibs=false`), so they load from the APKs. The module aborts if a future build has deflated libs.
  - The ROM allowlist covers 25 of the 27 privileged permissions. The module adds `android.permission.OBSERVE_ROLE_HOLDERS` + `com.google.android.googlequicksearchbox.permission.PAUSE_HOTWORD` in `privapp-permissions-velvet-extra.xml`, skipping its own file when re-run.
  - Then it runs `pm uninstall` on the /data copy. That wipes the Google app's local data (prefs, Voice Match); the Google account is untouched.
  - After reboot (80 s, clean): `codePath=/system/product/priv-app/Velvet`, `SYSTEM … PRIVILEGED PRODUCT`, `MANAGE_HOTWORD_DETECTION`, `CAPTURE_AUDIO_HOTWORD` and `OBSERVE_ROLE_HOLDERS` all `granted=true`. The ASSISTANT role stayed with Google. No crashes or privapp errors. The phone has the `soundtrigger` HAL (`android.hardware.soundtrigger@2.0::ISoundTriggerHw/default`) for DSP hotword.
  - After flashing: allow the Google app's microphone again, then go to **Settings > Apps > Choose default apps > Digital assistant app > ⚙ next to Device assistance app > Hey Google & Voice Match**. The Google app's own Settings menu doesn't show it in 17.80. adb shortcut: `am start -n com.google.android.googlequicksearchbox/com.google.android.apps.search.assistant.surfaces.settings.deeplink.AliasAssistantSettingsGatewayActivity`.
  - **The Gemini app (`com.google.android.apps.bard`, a /data shell app) sits on its logo after the flash** until the Google app has re-initialized online, because its data was wiped. It was stuck on 2026-12-03 because the phone had 100 % internet loss at the time. It needs working internet once.
  - Removing: Settings > Apps > Google > Uninstall updates **first**, then remove the module.
- Scrolling: the window acts as a touchscreen, so click-hold-drag; the mouse wheel does nothing. Android Auto also shortens lists while "driving"; console `restrict none` lifts that in the DHU.
- Laptop launcher: Start menu > **"Android Auto car screen (test)"** → `C:\Users\bk\Scripts\android-auto-car-screen.ps1`. It checks adb, checks that port 5277 is listening on the phone, sets the forward and opens the DHU in its own console (type `restrict none`, `mic begin`, `day`/`night`).
- Which apps show up: only apps built for Android Auto (media, messaging, navigation, plus the Car App Library categories: parking, charging, POI, weather…). On this phone: Maps, Spotify, YouTube Music, WhatsApp, Samsung Messages, Google/Gemini, Phone. List them with `cmd package query-services -a android.media.browse.MediaBrowserService` and `-a androidx.car.app.CarAppService`.

**Removing:** Settings > Apps > Android Auto > Uninstall updates *first*, then remove the module (otherwise /data holds an update with no system base, which can stop boot). Recovery: hold Volume Down at boot = Magisk safe mode. Dev ask in #877: ship `AndroidAutoStubPrebuilt` in `/product/priv-app` again.

**XDA follow-ups (2026-12-03):**
- #877 edited with an "Update": DHU end-to-end test, first-run TTS download, stay in setup, Google app mic permission for Gemini, @msultaan mention.
- [#880](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843701) replies to msultaan [#878](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843631) ("KernelSU Next: app disappeared after installing the module").
  - Disappearing right after flashing is by design: `pm uninstall` of the /data copy; the system copy appears after reboot.
  - If it's still missing after reboot, the `system/` folder isn't mounted. Causes: official KernelSU without a [metamodule](https://kernelsu.org/guide/metamodule.html), `skip_mount`/`disable`, or the module switched off. KernelSU Next has built-in mounting.
  - Asked for `ls` of the module dir, `/product/priv-app/AndroidAuto`, and `pm path`.
  - The module is untested on KernelSU. Copy: `6_notes/github_issues/xda_post_28_reply_msultaan_kernelsu.txt`.
- **KernelSU Next result: crash/reboot loop** ([#881](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843733)). With the module enabled, "every app crashes and the phone restarts several times". After disabling: the module dir holds the 4 APKs, and `/product/priv-app/AndroidAuto` is absent (because it's disabled).
  - Suspects: the XML came out empty because `dumpsys` parsing failed in ksud's installer env → privapp enforce → system_server soft-reboot loop; wrong SELinux label on the module files; or the `system/product/etc/permissions` mount replacing rather than merging.
  - [#883](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843758) gives cleanup steps (remove the module, reinstall from the Play Store) and asks for `cat` of the XML, `ls -lZ` and `ksud -V`. Copy: `xda_post_30_reply_msultaan_kernelsu_crash.txt`.
  - **Both modules are now Magisk-only:** `android_auto_system` **v3** and `google_app_system` **v2** abort when `$KSU=true` or `$APATCH` is set. AA v3 also aborts if the privileged-permission list is empty (the Google module already did).
  - The zips attached to #877 and #882 were replaced, and both posts got a "Not for KernelSU or APatch" line.
- **"Hey Google" module posted:** [#882](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843750) (`google_app_systemizer_v2.zip`; plain steps + dev ask to ship Velvet in /product/priv-app + technical spoiler). Copy: `xda_post_29_hey_google_module.txt`. User-tested: "Hey Google" works after the module + Voice Match.
- **"Hey Google" broke again on 2026-12-04, and the phone rebooted twice. It's the S10's voice chip, not the module.** Re-recording Voice Match made the Google app (17.80.14; msultaan has the same on 17.81.18 / S10+, [#891](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844950)) load a **110628-byte** keyphrase model into the DSP (`DetectorType=trusted_hotword_dsp`).
  - The Exynos VTS chip has a fixed **0xB500 = 46336-byte** slot for Google models (`sound/soc/samsung/vts/vts.h`: `SOUND_MODEL_GOOGLE_SIZE_MAX`, "defined in firmware"). It's the same in Samsung's stock S10 kernels (googyanas/GoRhanHee trees), so it isn't the ROM's kernel, and there's no `READ_GOOGLE_VERSION` ioctl anywhere (the HAL logs `Google Version : 0`).
  - HAL bug: `sound_trigger.primary.exynos9820.so` (32-bit, loaded by `android.hardware.audio.service`) `load_modelbinary()` does `memcpy(mapped_buf, model, len)` at 0x625e **before** `cmp r6,#0xb500` at 0x6284. That check only trims the size given to the ioctl. Result: `buffer overflow Model size[110628] > Mapped bufsize[46336]`. Then either a SIGSEGV in `__memcpy_a53` (audio HAL crash loop, 5 crashes in 20 s → reboot) or a cut-off model reaches the chip → `VTS VoiceTrigger Value Failed to configure` / `Transaction timeout` → kernel BUG in `vts_start_ipc_transaction` ← `set_vtsvoicerecognize_mode` → **kernel panic** (`SYSTEM_LAST_KMSG_*_KP`, S-Boot "SWRESET by KP").
  - Fix (stability, not Hey Google): Magisk module **`sthal_google_model_guard`** (`4_modules/magisk_modules/`). 12 Thumb instructions at 0x6256 move the size check in front of the copy. An oversized model returns 0 without the copy or the ioctl, so the kernel later refuses recognition with `Model Binary File not Loaded` before any IPC. `customize.sh` checks the stock md5 `e4c7aa49…` (or the patched `46afffe0…`). Verified after a reboot: `vendor_file` label, one audio-HAL PID since boot, no tombstones, `LOAD_PHRASE_MODEL -> 1`.
  - Dead ends: returning `-EINVAL` or `-EBUSY` → middleware `code 5` (INTERNAL_ERROR) → Android 17 restarts the audio HAL after every failed load, and the Google app retries every ~5 s (sound cuts out constantly; Gemini voice then says "check your internet connection"). Setting `maxKeyPhrases`/`recognitionModes` to 0 in the HAL's `sound_trigger_properties` (.rodata 0x2760) is read correctly by the framework but ignored by the Google app. Removing the HAL would leave the VINTF-declared `soundtrigger@2.0` missing (system_server wait risk).
  - **Fixed 2026-12-04 20:13: "Hey Google" works again through the Google app's software detector (on the CPU, screen on).** The Google app decides DSP vs software in two places, and both must say "no DSP":
    1. Android framework: `AlwaysOnHotwordDetector.initialize()` (runs in the Google app's process) drops sound-trigger modules whose `getSupportedModelArch()` is `"injection"` (the fake test HAL). If none are left: `IllegalStateException("No DSP module available to attach to")`. Our HIDL 2.0 HAL can't set an arch (empty).
    2. The Google app itself (`HDM.DspAvailabilityProv`, obfuscated `fxov.a`): `supported = flag45416019 ? false : (platformPropsWhitelisted ? true : …)`. The S10 is on Google's server allowlist, so with only step 1 the app kept trying DSP, logged "Retry for start error reaches the maximum limit 3", and gave up. Phenotype flag **`45416019`** in config package `com.google.android.libraries.search.soda_apa.device#com.google.android.googlequicksearchbox` (default false) forces "DSP hotword not supported by platform".
  - The fix is an Xposed module for **Vector** ([JingMatrix/Vector](https://github.com/JingMatrix/Vector), LSPosed successor, v2.2 canary 3120): **`S10HotwordSoftware` v4**. APK in `4_modules/xposed_modules/`; source and `build.sh` in `3_fixes/hotword_software_fallback/` (javac + d8 + aapt2 against compile-only Xposed API stubs, signed with the local test key). Scope: Google app only. It (1) returns `"injection"` for the Samsung SLSI module's arch and (2) hooks the Phenotype flag reader and returns the class's own static TRUE constant for that one flag (found by reflection: the static field of its own type whose boolean getter answers true). The reader's names are obfuscated and change with every Google app build (17.80.14: interface `gojb`, impl `gopa.a(String pkg, String flag)`, which delegates to `gokm.a`). So v3's `FlagReaderFinder` parses the app's `classes*.dex` itself: it finds the string `"45416019"`, the `const-string` (0x1a/0x1b) using it, the next `invoke-virtual/interface` to a `(String,String)->Object` method, and the classes implementing that interface. It runs once per Google app build on a background thread (1–2.5 s on the S10, 0.5 s on the PC) and caches the result in the Google app's `files/s10hotwordsw_flagreader.txt` (key = APK path + mtime). The first start after a Google app update hooks too late (the DSP decision is already made), so v4 restarts the `:interactor` process once after the scan (only if the cache saved, so it can't loop; Android rebinds the voice service at once). No manual force stop. Screen off: no wake (software detector only runs while awake). On the lock screen it wakes; Gemini then says it can't see the screen, which is normal. v2 hard-coded `gokm` and would have done nothing on msultaan's 17.81.18.
  - Proof: Vector log `[S10HotwordSW] flag 45416019 -> true (DSP hotword off)`, then (v3, cached) `flag hook on gopa.a (cache)`, `SODA session starting (require_hotword:1 …)`, `AudioIn … AUDIO_INPUT_FLAG_HW_HOTWORD`, `rec start … src:HOTWORD pack:com.google.android.googlequicksearchbox`, and after the user spoke `HDM. #onDetected. hotword detected`. The user asked "what day is today" and got the answer. No new tombstones.
  - Notes: the overlay that "Hey Google" opens shows only the mic (no text box or send button); that's normal. The very first query after the Google app restarted said "check your internet connection" once, then everything worked. Expect it to work only while the phone is awake (software detector), and to use a bit more battery than the chip would.
  - Dead end: the GMS debug override broadcast `com.google.android.gms.phenotype.FLAG_OVERRIDE` (extras `package`, `user`, `flags`, `values`, `types` and `commit`, read from `FlagOverrideChimeraReceiver`) reaches GMS 26.46.33, which logs `Successfully set flag overrides? %b` (value redacted), but nothing lands in `phenotype.db` `flag_overrides`. Hand-editing the DB would mean copying GMS's experiment-state cloning (`SetFlagOverridesOperation`), so the flag is set in-process instead. For reference: in `flag_overrides`, type 1=long, 2=boolean, 3=double, 4=string, 5=bytes; account_id 0 = the empty "" account.
  - Vector install traps: an APK installed by `adb install` (incremental by default) sits on an incfs mount the Vector daemon can't see ("Failed to find path of …"). Use `adb install --no-incremental`. CLI: `/data/adb/modules/zygisk_vector/cli modules ls|enable`, `scope set <pkg>/0`, logs in `/data/adb/lspd/log/`.
  - Testing traps: bind-mount a test lib only after `chcon u:object_r:vendor_file:s0` and in the global namespace (`su -mm`). Killing the audio HAL while the Google app is mid-load caused one reboot. `.text` file offset = vaddr − 0x1000 in this lib (`.rodata` offset = vaddr).
  - Where the setting is: in 17.80 "Hey Google & Voice Match" isn't in the Google/Gemini settings menu, only under Settings > Apps > Choose default apps > Digital assistant app > ⚙. Gemini's account (kimera) vs Chrome's (bloodykheeng) doesn't matter for this.
  - Posted as [#892](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845107) (copy `6_notes/github_issues/xda_post_34_reply_msultaan_hey_google_vts_crash.txt`).
- msultaan [#884](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843764) will switch to Magisk once they have a PC. The user's reply [#885](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843773) suggests VS Code + Claude Code + USB debugging and links this knowledge base (edited with emojis and named links; XDA opens outside links in a new tab by itself). Copy: `xda_post_31_reply_msultaan_ai_agent_tip.txt`.
### 20. Issues by ROM version: what the dev fixed, what we still carry (tracker, audited 2026-12-04)

**r8 (2026-12-07) status for every row is in §21** (dev took our audio lib patch; engmode, close_range, SELinux mappings, OMC mounts are in the ROM now).

Why this exists: a new release can silently drop one of our fixes, because a clean install resets settings and an update rewrites /vendor. On 2026-12-04 the user's screen went dark and flickered in the sun on r7. The R34 HBM fix had been lost in r6 because we dropped `hdr_dimming_fix` thinking "the ROM has it now". The ROM had only the HDR half. This table became the "still there in r7" post to the dev, [#893](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845118) (2026-12-04, `6_notes/github_issues/xda_post_35_r7_still_open_for_dev.txt`). Update it and post again after the next release, and **after every update run `tools/audit_fixes.sh`** (read-only; `su -c 'sh /data/local/tmp/audit_fixes.sh'`). It checks every row below.

Post links: `P` = `https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-`.

| Issue | R34 (Nov 17-19) | r6 (Dec 1-2) | r7 (Dec 2-4) | Who fixes it now | Reported |
| --- | --- | --- | --- | --- | --- |
| **Screen dark / flickering in direct sun** (sunlight HBM past the panel range) | found, our RRO (`hdr_dimming_fix`) | **lost**: we dropped the module | **back**. ROM overlay `S10DisplaySafe` keeps HBM at 5000 lux (`mBrightnessMax` 1.9). New module `sunlight_hbm_fix` v1 (2026-12-04) → `minLux: 100000` | **us** (dev: not fixed) | [#696](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823583) |
| **Screen black in sun, won't wake** (Accidental touch protection + IR-blinded proximity) | found, setting off | reset by clean install | was **on** again (`screen_off_pocket=1`), set to 0 (2026-12-04) | **us** (ROM default still on) | [#692](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823464) |
| HDR dimming while scrolling | found, our RRO | **in ROM** | in ROM (HDR map = SDR) | dev | [#694](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823502), [#701](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823678) |
| Bluetooth pairings lost at reboot | found, our lib patch | ? | **in ROM**: vendor `libbluetooth_jni.so` sha = our patched `e4180f32…` | dev (took our patch) | [#695](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823566), [#700](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823652) |
| Bixby key unmapped | found, `bixby_key_assist` | in ROM (`key 703 ASSIST`) | in ROM | dev | [#701](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823678) |
| QS Mobile data tile does nothing | found, `data_tile_fix` | fixed in ROM | fixed | dev | [#715](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825281) |
| 5 s system_server freeze on network loss (RTTS HAL) | found, `rtts_stub` | fixed in ROM | fixed | dev | [#715](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825281) |
| 5 s lag before Confirm PIN / ISehEngmode lookup flood | found | still | still (18 audit lines in dmesg) | **us** (`engmode_stub`); dev: not fixed | [#690](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823381) |
| Missing Samsung apps (Photo Editor, Call Services, Smart View, Capture, Routines, Link to Windows, Nearby) | our /system/app modules | mostly bundled | bundled. **Semantic Core missing**; Samsung TTS, Intelligence Voice, Quick Share are /data installs | dev (partly) | [#693](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823467), [#706](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825076), [#716](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825292) |
| No region (CSC/OMC): no call recording / Live translate | found, fstab + `omc_region_fix` | still | still: re-applied (`ro.csc.sales_code=SWC`) | **us** | (notes) |
| Text call: audioserver crash (VOICE_TX null deref) | found, `audio_voicetx_crash_fix` | still (same lib `51a39bd6`) | still (same lib) | **us** | (notes) |
| Text call / Live translate replies not heard by caller | `textcall_uplink` | still | still (v8) | **us** | (notes) |
| Off-mode charging (static bolt) + Wi-Fi sharing | - | found: 489 dropped SELinux mappings | still (dev's own rules dead without them) | **us** (vendor cil via TWRP) | [#865](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90841689) |
| Hotspot turns itself off (no close_range on 4.14) | - | found, our kernel build | still (our kernel) | **us** | [#865](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90841689) |
| Weather "current location" spins (SLocation debloated) | - | found, `slocation_system` | still | **us** | [#865](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90841689) |
| Compass / Tools edge panel missing | (R34 too) | found, `quicktool_system` | still | **us** | [#865](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90841689) |
| Long-press power = system_server crash (Bixby agent missing) | - | - | found, settings `power_button_long_press 1` | **us** (settings) | [#893](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845118) |
| Android Auto "isn't part of your phone's operating system" | - | - | found, `android_auto_system` | **us** | [#877](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843590) |
| "Hey Google" never wakes (Google app not a priv-app) | - | - | found, `google_app_system` | **us** | [#882](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843750) |
| "Hey Google" crashes audio HAL / kernel panic (110 KB Google model > 45 KB VTS slot; HAL copies before size check) | ? | ? | fixed: `sthal_google_model_guard` (crash) + Vector + Xposed `S10HotwordSoftware` v4 (software detector, screen on) | **us** (+ Google app) | [#891](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844950), fix [#892](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845107) |
| Storage Agent spinner keeps returning ("Storage Agent update", stub can never upgrade) | ? | ? | found, stub disabled with `pm disable-user` | **dev** (drop stub) | [#893](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845118) |
| Battery "Learning usage patterns" forever, empty Daily usage chart (SDHMS debloated) | ? | ? | fixed 2026-12-05: `sdhms_system` (APKMirror 1.0.0-37 as priv-app) + Vector module `S10SdhmsResFix` v2 (stale framework IDs + SSRM popup) | **us** (dev: ship SDHMS from his base) | [#894](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90846177) |
| Gallery face grouping crash (`faceservice`) | - | - | found | open (TFLite on the 9820) | [#872](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843511) |

**Settings a clean install resets** (re-check after every update): `screen_off_pocket 0`, `power_button_long_press 1` + `function_key_config_longpress_type 1`, `navigation_bar_gesture_hint 0`, camera storage internal, default assistant = Google. On r7 the Live translate keys (`translate_during_calls_*`) are unset (defaults). Set them only if Live translate is used.

**2026-12-04 details.** `cmd overlay lookup android android:integer/config_autoBrightnessHbmAmbientLux` gave 5000. The ROM's `S10DisplaySafe` overlay (`com.artisanrom.s10.display.safe`, priority 62) caps the nits curve at 800 but leaves HBM on. Our `S10SunlightFix.apk` (`3_fixes/sunlight_hbm_overlay/`, package `com.bloodykheeng.s10.sunlightfix`, static, priority 999) only sets the integer to 100000. It does **not** override the HDR map, which the ROM now provides. Built with build-tools 37.0.0 + android-37.0 `android.jar`. Zip it with Python `zipfile` (forward slashes), not Windows PowerShell 5 `Compress-Archive`. After the reboot: lookup = 100000, `mHbmData=HBM{minLux: 100000.0`.

**XDA 2026-12-04.**
- msultaan [#887](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844623): their photo shows **Android Auto projecting in a real car** (WINCA head unit, Maps + Spotify), the first real-car confirmation of `android_auto_system`. Their open points: "Hey Google" doesn't wake; the Bixby key opens Gemini in typing mode; the Spotify card is narrow.
  - Our phone does the same with the Bixby key. `KEYCODE_ASSIST` opens the Gemini typing bar. `KEYCODE_VOICE_ASSIST` starts `android.speech.action.WEB_SEARCH` → `voicesearch.handsfree`, but nothing visible appears. So that's how Gemini handles a button press, not a module bug.
  - Our reply: [#889](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844920) (`xda_post_32_reply_msultaan_hey_google_aa_card.txt`). It covers the Hey Google checklist. On a systemized Google app without a Play update, Settings shows **Turn off**, not Uninstall. It also explains the narrow card as Android Auto's split layout.
- ABDELHAK GUERRAH [#888](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844739) asked whether NetHunter works with USB Wi-Fi adapters.
  - `/proc/config.gz`: `CONFIG_CFG80211=y`, `CONFIG_MODULES=y` (0 modules), but no `MAC80211`, `ATH9K_HTC`, `RT2800USB`, `RTL8187`, `RTL8XXXU`, `MT76` or `USB_CONFIGFS_F_HID`.
  - Our reply: [#890](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844921) (`xda_post_33_reply_abdelhak_nethunter_usb_wifi.txt`).
- msultaan [#891](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90844950): "Hey Google" still dead after the checklist; their logs show the VTS chip timing out on `GOOGLE_TRIGGER_MODE_ON`. Same cause as our crash (see the "Hey Google broke again" bullet). Answered in [#892](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845107) (2026-12-04): cause, both modules attached (`sthal_google_model_guard.zip`, `S10HotwordSoftware_v4.apk`), Vector + Zygisk Next steps for their KernelSU, credits RibosomeK/hotword-arch-fix and JingMatrix/Vector. Copy: `xda_post_34_reply_msultaan_hey_google_vts_crash.txt`.
- [#893](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90845118) (2026-12-04, `xda_post_35_r7_still_open_for_dev.txt`): one post for the dev sonfeciaraba (member 13485842) from this §20 table. **Mentions:** a plain name or "@name" typed into the BB code box is just text and sends no alert; write `[USER=13485842]@sonfeciaraba[/USER]` (id from the member link `/m/<name>.<id>/` or `data-user-id` on their post). #893 was edited a few minutes after posting to add it (inside the edit grace window, so no "last edited" mark). "Fixed, thank you" (HDR, Bluetooth, Bixby key, data tile + RTTS, bundled apps) and 14 open items, each with what you see, what the ROM could change and a link to the original post, plus a technical spoiler. Before posting, every post number was re-read from the live thread: several in these notes were one too high (posts got deleted), now corrected.
- [#894](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90846177) (2026-12-05, `xda_post_36_sdhms_battery_chart_for_dev.txt`): SDHMS / battery chart write-up for users + the dev (mention `[USER=13485842]`). Attached `S10SdhmsResFix_v2.apk` and `sdhms_system_installer_v2.zip` (2 KB: Samsung's APK is **not** in it; `customize.sh` takes the APKMirror APK from `/sdcard/Download` and checks sha256 `c97b2ea9…`). The browser upload tool caps a call at 10 MB, another reason not to ship the 13 MB APK.
- ted5362903 [#886](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843994) asked the dev for "full AI" (no reply needed; the Galaxy AI limits are in #866).

### 21. R37 r7 -> r8 without Format Data (2026-12-07, done)

r8 = [GitHub `v35-r37-r8`](https://github.com/yuefdev/YuROM-Ultra/releases/tag/v35-r37-r8) (2026-12-06, dev post [#900](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90848266)).
SM-G973F = 6 DATA zips + 11 KB INSTALLER, 5.48 GB, all sha256 = `SM-G973F_PACKAGE.json`. Files in `1_rom_firmware/R37_r8/`.

**How the installer decides "upgrade".** It hashes vbmeta, dtb, dtbo, **boot** and system against `artisan/upgrade-sources.tsv`
(v35-beta, r1-r7, 8 allowed boot hashes), then vendor (or a known "hotfix" `vendor_sepolicy.cil` hash). Any mismatch = abort
*before the first write* ("userdata was not changed"). system/vendor only need **>=** the stock sector count (our ExtremeROM
layout is bigger, fine). Our r7 had a Magisk/close_range boot and an edited vendor, so: `tools/twrp_r7_to_r8_upgrade.sh`
1. dd stock `r7_boot.img` (6391318e…) and the whole stock `r7_vendor.img` (d92eb60f…) back;
2. run the r8 `update-binary` (exit 0);
3. dd `r8_boot_magisk.img` (r8 boot 5aad17f6… patched on the phone with `/data/adb/magisk/boot_patch.sh`,
   flags from the current boot's `.backup/.magisk`: KEEPVERITY=false KEEPFORCEENCRYPT=false PREINITDEVICE=sda34);
4. checked in TWRP: system 78245044…, vendor 583659c1…, dtbo, boot readback all = manifest. Boot 75 s, Enforcing, Magisk 31.1.

**Traps hit.**
- `adb push` into `/data/yurom_ota` = Permission denied (dir is `0770 system:cache`). Pushing to `/data/local/tmp` and
  `mv` as root looks fine, but **mv keeps the file's FBE encryption**: in TWRP every moved file gave `Required key not
  available` (the script couldn't even be read, so nothing was written). Fix: push **from TWRP** (its adbd is root) straight
  into `/data/yurom_ota`. Files *created* in that dir are readable in TWRP; `cp` (new inode) is fine, `mv` is not. Check
  with `head -c 16 f` in TWRP before running anything.
- The installer prints with `>"/proc/self/fd/$OUTFD"`. From `adb shell` neither fd 1 nor an inherited fd 9 works
  ("can't create"), so you get no messages. Judge it by the exit code + hashing the partitions afterwards.

**What r8 fixed that we carried (verified on the phone, `tools/audit_fixes.sh` + logs):**
| Our workaround | r8 | Action |
| --- | --- | --- |
| `audio_voicetx_crash_fix` (Text call audioserver crash) | `/system/lib64/libaudiopolicymanagerdefault.so` sha = **our patched `a88fb2b6…`** (dev took our patch) | module **removed** |
| `engmode_stub` (5 s Confirm PIN lag) | real `vendor.samsung.hardware.security.engmode@1.0::ISehEngmode/default` registers, 0 lookups in dmesg | **removed** |
| our close_range kernel (hotspot) | r8 ArtisanKRNL v3.1.5 #2 (Dec 4) has `sys_close_range` in kallsyms | r8 boot + Magisk only |
| vendor SELinux mapping fix (off-charging, Wi-Fi sharing) | r8 cil has `lpm_31_0`, `exported_wifi_prop_31_0` (462 mappings; 23 of our 489 left out on purpose) and the live policy has the `macloader exported_wifi_prop` rules | no vendor edit |
| OMC fstab/rc (prism/optics) | in r8 vendor (`09-yurom-omc-prism.rc`, fstab) | no vendor edit |
| `omc_region_fix` | r8 sets `ro.csc.sales_code=SWC` itself, but `ro.csc.countryiso_code=TR` and `mdc.sys.omc_salescode` empty | **kept** (sets CH + all props) |
| `quicktool_system` (18.0.00.2) | QuickTool 16.0.19.0 bundled | **removed** 2026-12-07 (user: Tools edge panel + compass work on r8's) |
| `sunlight_hbm_fix` | sunlight HBM rewritten through `ISehLights` V1, HBM still starts at 5000 lux | disabled, **test in the sun**; re-enable if dark |
| `android_auto_system` (full AA 18.1) | `AndroidAutoStubPrebuilt` (stub that downloads AA from Play) in `/system/product/priv-app` | **kept**: PM picks our full app (higher version); stub stays hidden |
| `google_app_system`, `sthal_google_model_guard` + `S10HotwordSoftware` | only privapp permissions, no Velvet APK; sound-trigger lib still stock `e4c7aa49` | **kept**, Hey Google hooks active after boot |
| `slocation_system` (2.2.68) | SLocation left out (2.1.28.10 crashes in system_server) | **kept** |
| `sdhms_system` + `S10SdhmsResFix` | no SDHMS | **kept**. r8 moved framework IDs again (0x010e017a -> 0x010e017c, 0x0107008c -> 0x0107008d); the hook resolves by name, so it just worked |
| `textcall_uplink` | dev "patched Text Call / Incall playback routing" = our lib patch above | **kept**, retest Text call |
| (new) `textcall_bixby_flag` | r8 sets `SEC_FLOATING_FEATURE_COMMON_SUPPORT_BIXBY=FALSE` -> Text call menu hidden | **added** (see below) |

User-tested on r8 (2026-12-07): off-mode charging (bolt, then battery %), hotspot + Wi-Fi sharing, RegiStar double-tap screenshot, compass/Tools. Auto-brightness follows a flashlight (real sun test pending). **Text call was missing in the in-call screen** (only Live translate) on the boot where `omc_region_fix` was disabled for the test: r8 alone gives `ro.csc.countryiso_code=TR` and an empty `mdc.sys.omc_salescode`. Module back on (CH/SWC), recheck in a call. r8's `persist.sys.unica.pif=true` (PlayIntegrityHooks) is left at the default: BASIC comes from the genuine TEE either way (see §17). Boot denials are the usual
vendor_init / service_manager noise (no new domains). The audit's `close_range` and BT-pattern greps use `\|` that toybox
grep doesn't take: trust the kallsyms check above.

**Text call gone on r8 (Call settings + in-call), real cause = a floating feature, not the region.** Settings search still
finds "Text call", but Call settings > Call assist shows only Call screening / Live translate / Record calls. The
`omc_region_fix` theory above was wrong. Traced in TelephonyUI (`dexdump -d` of `/system/priv-app/TelephonyUI` classes2.dex):
`CallSettingsMenuFeatureUtils` shows Text call only if `isBixbyTextCallSupported()` (CSC `CscFeature_VoiceCall_ConfigOpStyleForBixbyTextCall`;
empty counts as supported) **and** `semIsScreenCallAvailable()` **and** `isSupportBixbyClient` = `!CscFeature_Common_DisableBixby &&
SEC_FLOATING_FEATURE_COMMON_SUPPORT_BIXBY`. Logcat said `isSupportBixbyClient = false`: r8's `/system/etc/floating_feature.xml`
has `COMMON_SUPPORT_BIXBY` = **FALSE** (the dev's `sidekey-fix-r8` for the long-press-power crash when Bixby Agent is absent,
`persist.sys.yurom.sidekey_fix_r8=1`). Fix: Magisk module `textcall_bixby_flag`. Its `post-fs-data.sh` runs before Magisk mounts
modules, copies the ROM's own floating_feature.xml each boot (follows ROM updates), sets only that key to TRUE (one-line diff,
`system_file` context) and drops the overlay if the edit fails. Safe here because the side key is already set to Power off by
settings (`function_key_config_longpress_type 1`, `..._selected_item long_press_power_off`, see the long-press crash above), so
nothing calls BixbyService. After reboot: `isSupportBixbyClient = true`, Text call is back in Call assist. How to find this kind
of thing: search logcat for the `CM.CallSettingsMenuFeature*` / `FT.TuiFunctionFeature` lines, then read the method in dexdump.
User-confirmed: Text call button in calls, the caller hears replies, long-press power = Power off menu.
**Text call settings page can't scroll to its last line** ("• Voice transcription might not be accurate." sits on the
screen edge): TelephonyUI layout bug, not the ROM. `dumpsys activity top`: `container_main_layout` is 2280 px tall (full
window) under a CoordinatorLayout whose app bar collapses to 283 px, so the RecyclerView (content 2045 px) thinks it all fits
and won't scroll, while its last ~50 px are below the screen. Nothing else is hidden (checked with `font_scale 0.9`, where
it all fits). Workaround: one step smaller font. uiautomator clips node bounds to the screen, so use `dumpsys activity top`
for real view sizes.

**Hotspot on mobile data: tile turns on, then straight off (2026-12-09, fixed by a setting).** Worked only after Wi-Fi was
switched on first. Not the old close_range / SELinux bugs (§8, §9c). Cause: the hotspot band was the One UI default
"dual band" (2.4 + 5 GHz). Samsung keeps that in its own provider, not in AOSP's softap config:
`content query --uri content://com.samsung.android.wifi.softap/softapInfo` showed `CURR_DUAL_AP=1`, channels `{1=0, 2=149}`.
The chip can't run two APs here (`supportBridgedApStaConcurrency false`), so `SoftApManager` logs `Fallback to single AP mode
with band 3` (band 3 = 2.4|5 GHz), and the S10's old HIDL hostapd can't take a combined band: `CreateHostapdConfig: band= 3`
-> `Failed to create config params` -> `WIFI_AP_STATE_CHANGED` 14 (failed). With Wi-Fi on, the framework logs "forcing to
enable in 2.4GHz in dualap because of Wi-Fi ON", sends band 1, and it works; that's why tapping Wi-Fi first "fixed" it.
Fix: Settings -> Connections -> Mobile Hotspot -> Configure -> Band = **2.4 GHz** -> Save (afterwards `CURR_DUAL_AP=0`,
`CURR_BAND=[1]`). "5 GHz preferred" was not tested (it may hit the same combined-band path). Verified with Wi-Fi off and
mobile data on: hotspot stays enabled (AP state 13). A `content update` on the provider alone does not change it: system_server keeps its own
cached copy that only the Settings save path refreshes. Debug path: `logcat -b all | grep -iE "SoftApManager|hostapd|
WifiApConfig|AP_STATE"` while tapping the tile, then decompile `/system/framework/semwifi-service.jar`
(`SemWifiApConfigStore`) to find where the band comes from.

**"Auto rotate turns itself on" (2026-12-09, open, no culprit found).** Checked: no Modes and Routines (`routine.db` has
none), no third-party app with WRITE_SETTINGS (`appops get <pkg> WRITE_SETTINGS` over `pm list packages -3`), RegiStar back-tap is set to
screenshot only. Only one record survives: `settings list` history (`dumpsys settings`) keeps just the **last** change per key,
and the `events` log ring (512 KiB) only reaches back about an hour, so earlier causes are gone by the time you look. How to
read it: `logcat -b events | grep wm_user_rotation_changed` -> `[mode, rotation, callerPid]`; the Quick Settings tile shows
as SystemUI's pid with `SRotationLockTile: handleClick` in main log and `PUT_ret(/system/accelerometer_rotation),
callingPackage:android`. Gotcha: every `uiautomator dump` logs `[0,0,pid]` (it freezes rotation while dumping), so ignore
those. Most likely an accidental tap on the Auto rotate tile (first tile of the second row, right under where the thumb
swipes down). To catch it for sure: a Magisk `service.d` script running `logcat -b events,main,system -f <file> -r 512 -n 3
-e 'wm_user_rotation_changed|SRotationLockTile|accelerometer_rotation'`, or raise the log buffer (Developer options ->
Logger buffer sizes).

**Phone "temperature unusual / crashing?" check (2026-12-09):** no crashes or unexpected reboots found, CPU 47-51 °C
while charging (normal). `uptime` load
~13 comes from TrustZone kernel threads (`tz_worker_threa`) parked in D state, which counts toward load but uses no CPU:
cosmetic.

XDA [#906](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90848521)
(2026-12-07, `xda_post_40_r8_status_for_dev.txt`, `textcall_bixby_flag.zip` attached): r8 status for the dev: fixed in r8
(audio lib = ours, engmode, close_range, SELinux mappings, prism/optics, QuickTool, TTS/IVS/Quick Share as system apps,
power long-press), the new Text call regression + suggestion (keep COMMON_SUPPORT_BIXBY TRUE; the settings migration alone
stops the crash), still open (sun test pending, Hey Google sound-trigger lib still stock, SLocation, SDHMS chart, countryiso
TR / empty omc_salescode, Storage Agent stub, Semantic Core, AA stub untested, faceservice watch), and the rooted no-wipe
upgrade recipe.

XDA 2026-12-07: [#903](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90848420) msultaan sunlight steps (+ `sunlight_hbm_fix.zip`, "try r8 first"), [#904](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90848421) Thalles4962: SDHMS fix on KernelSU Next needs ZygiskNext/ReZygisk + module mount, asked for output, [#905](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90848423) mohsenksn: clean install steps for the S10+ and known limits. Copies `xda_post_37/38/39_*.txt`. XenForo rejects a second post within 8 s ("You must wait at least 8 seconds"); the text stays in the box, just submit again.

**Good Lock RegiStar not listed in Good Lock** (user sideloaded `com.samsung.android.app.galaxyregistry` 1.0.73): Good
Lock only lists plugins its store offers for the model (none for SM-G973F on API 37), but the app runs. It has no
launcher icon: open it with `am start -a com.samsung.android.app.galaxyregistry.action.SETTINGS`. Back-Tap action
works on the S10: accelerometer detector (`[GR]_BackTapSensorManager: BackTapAccelerometer started Listening`), starts
again by itself after a reboot. Set: Back-Tap On, Double Tap = "Take and share screenshot".

### 22. R37 r8 -> r10 without Format Data (2026-12-10, done, skipped r9)

r9 (2026-12-07) and r10 (2026-12-08) are system-only updates: r10 writes vendor/boot/dtb/dtbo/vbmeta too, but boot is
byte-identical to r8's stock boot (`5aad17f6...`), so **our r8 Magisk boot (`2f2fe84c...`) is also the right rooted boot for
r10**. New in r9/r10: Galaxy AI Photo Assist (S26 hooks), AI Eraser, Galaxy Store language packs `-9` fix
(`libenn_user_lib.so`), video pause/resume fix (`libstagefright`), cutout/status bar overlay, softer haptics, per-model
About phone names. And **r10 sets `COMMON_SUPPORT_BIXBY` back to TRUE** (our `textcall_bixby_flag` log now says
`source was: TRUE`), so the Text call menu is fixed upstream and that module is a harmless no-op. Removed it (Magisk `remove` flag). User-tested on r10: Text call in a real call and AI Eraser work.

How (script `tools/twrp_r8_to_r10_upgrade.sh` in the S10 workspace):
1. Read the new installer first: `artisan/upgrade-sources.tsv` lists every accepted source (v35-beta, r1-r9) with
   vbmeta/dtb/dtbo/system/vendor hashes and 8 boot hashes each; `chunks.tsv` has the target images. The check order is
   vbmeta, dtb, dtbo, boot, system, then vendor; any mismatch aborts before writing ("userdata was not changed").
2. Hash the phone's partitions in Android (root): vendor/vbmeta/dtb/dtbo matched stock r8, boot = Magisk. Gotcha: a one-shot
   `dd | head -c 5916614656 | sha256sum` of system gave a wrong hash on the phone (toybox `head -c` over 4 GB); hashing per
   1 GiB chunk against `chunks.tsv` showed system was untouched. Check in chunks.
3. Download on the laptop (C:, D: was full), check `SM-G973F_SHA256SUMS.txt`, take the stock boot from
   `DATA_6of6.zip` -> `images/boot/0000.part`.
4. `adb reboot recovery`, push the 7 zips into `/data/yurom_ota/` **from TWRP** (17 MB/s, ~6 min), stock boot + script into
   `ours/`. Script: dd stock r8 boot -> run `update-binary 3 9 <zip>` -> dd Magisk boot back -> check.
   The OUTFD trick printed `can't create /proc/self/fd/9` this time (no installer text), but rc=0, and the line numbers ran
   through write + readback to the end. Verified afterwards: system chunks = r10 `chunks.tsv`.
5. Reboot: boot_completed in ~85 s, Magisk 31.1, Enforcing, verifiedbootstate green, all 16 modules unchanged, no crashes,
   Vector hooks loaded (SDHMS fix, hotword), hotspot band still 2.4 GHz.

Still missing in r10's own /system (checked by mounting `/dev/block/by-name/system` read-only on a separate mount point,
so Magisk overlays don't hide it): SamsungDeviceHealthManagerService, SLocation, Semantic Core. Also still open: the
sound-trigger lib (vendor unchanged since r8), the Storage Agent stub, and the dual-band hotspot default. Reported as XDA
[#930](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90853037)
(2026-12-10), along with #926-#929 (Thalles KSU mount, mohsenksn Shizuku/root, hotspot band, sun test passed).

**Integrity on r8+:** the ROM ships its own Play Integrity Fix (`PlayIntegrityHooks` in framework.jar, toggle
`persist.sys.unica.pif` in Settings > YuROM Ultra, default ON, Pixel 8 `shiba_beta` fingerprint in `persist.sys.pif.*`).
The dev's notes claim BASIC only, with no bank/payment support. On this phone BASIC comes from the genuine Samsung TEE with
the toggle on or off (§17), and DEVICE/STRONG can't pass on an unlocked S10 without forged attestation.

### 23. r10 checks 2026-12-19: WhatsApp contacts, call uplink on BT headphones, lag, auto-rotate, oraimo game mode

- **New contacts never show in WhatsApp** (even after Refresh): WhatsApp's Contacts permission was denied
  (`dumpsys package com.whatsapp` -> `READ_CONTACTS: granted=false`, `appops get com.whatsapp READ_CONTACTS` -> `ignore`),
  so it only shows its old cached list. Fix: `pm grant com.whatsapp android.permission.READ_CONTACTS` (+ WRITE_CONTACTS),
  `appops set com.whatsapp READ_CONTACTS allow`, then WhatsApp > Contacts > Refresh (user-confirmed working 2026-12-19). The contacts themselves are fine
  (Google + Samsung accounts in `content://com.android.contacts/raw_contacts`).
- **"I hear them, they can't hear me" on calls and WhatsApp with oraimo BoomPop Pro:** `dumpsys telecom` showed every
  call that evening (failing and working) routed to `TYPE_BLUETOOTH_SCO` = the headphones' mic, `MUTE_OFF`. `dumpsys
  bluetooth_manager` showed SCO opening normally each time (mSBC 16 kHz, `BTA_AG_SCO_OPEN_EVT`). So the phone side was
  the same in the bad and good calls. Uplink on SCO comes from the headset mic, so the likely cause is the headphones
  (mic state / game mode / a hiccup in the headset's HFP link), not the network and not the ROM. Quick test when it
  happens: tap the in-call audio button and switch to Phone; if they hear you then, it's the headset mic.
  Where to look: `dumpsys telecom` (per-call `AudioRoute[...]` history), `dumpsys bluetooth_manager` (HeadsetStateMachine
  `rec[...]`, `BTA_AG_SCO_*`, `setAudioParameters() ... g_bt_sco_codec_type`).
- **Lag:** CPU mostly idle (load ~13-16 is TrustZone D-state threads, §21), light thermal throttling while charging
  (status 1-2, AP 45-47 °C). The real cost: ~2.7 GB in swap after 33 h uptime with heavy apps resident (two Photos apps,
  Maps, Gmail, Health, YT Music). Restart now and then, close the duplicate Photos app, consider RAM Plus off.
- **Auto-rotate:** the v1 logger (§21) showed ~22 changes Dec 15-18, all `PUT_ret(/system/accelerometer_rotation),
  callingPackage:android` with **no** `SRotationLockTile: handleClick` before them, so not the QS tile; `callingPackage:android`
  only means the write happened in system_server (tile, Settings, Game Booster and WindowManager all look like that). Its
  `-e` filter also matched no `events` lines, so the caller wasn't recorded. v2 (2026-12-19) adds foreground app
  (`ActivityTaskManager: START/Displayed`), `SGM:GameManager`, Game Booster, rotation-lock and `user_rotation` lines,
  1 MB x 4 files.
- **oraimo game mode without opening the app:** oraimo Sound (`com.transsion.oraimosound` 1.3.5) is built on JieLi's RCSP
  SDK (`com.jieli.bluetooth`); its code has `BUTTON_SETTINGS_CONTROL_GAME_MODE` / `KEY_FUNCTION_GAME_MODE`, i.e. a
  headphone button/gesture can be assigned to toggle game mode in the app's control settings (if the BoomPop Pro offers
  it). A Quick Settings tile would mean speaking JieLi RCSP over the headset's SPP channel
  (`fe010000-1234-5678-abcd-00805f9b34fb`) from our own app, while the oraimo app may hold the same link.
  **Not needed:** the BoomPop Pro Quick Start Guide (from the oraimo app) says the right cup's lower slot button does
  x1 = ANC, x2 = ambient/transparency, **x3 = game mode** (user-confirmed 2026-12-19). Right touch panel: double tap = play/pause or answer/end,
  hold 1 s = reject, swipes = track/volume, **palm cover = mic mute**. That palm gesture is the most likely cause of the
  "they can't hear me" calls above (mic muted while the user swapped the cups); wearing L/R swapped also hurts call quality.

### 24. Heat check 2026-12-23: a log flood + our own logger

Phone felt hot even after gaming (AP 43-47 °C, thermal status 1-2 while charging). Cumulative CPU since boot (4.8 days,
`ps -A -o TIME,PID,NAME --sort=-time`): system_server 15.7 h, **logcat 13.0 h (our rotation logger v1/v2)**,
surfaceflinger 12.3 h, SystemUI 6.3 h, audioserver 3.9 h, sensors HAL 3.5 h, GSA hotword process 2.8 h,
artisan-control 2.8 h, logd 2.7 h.
- **Log flood:** `logcat -d -b main` held 692,725 lines covering only 558 s (~1,240 lines/s), 429k of them
  `MDX.CastSdkClient` stack traces + 56k `GmsDynamiteLoaderImpl: ... Cast API wil not be functional!` from one pid =
  **ReVanced YouTube Music** (`app.revanced.android.apps.youtube.music` 9.35.54) on ReVanced GmsCore 0.3.13.2. YT Music's
  Cast client retried and logged in a loop, even while cached in the background; ActivityManager killed it with
  `excessive cpu 95170 during 300041` (32 % of a core). Chain: `No such module known:
  com.google.android.gms.cast.framework.dynamite` -> "temp fix" version -> `ClassNotFoundException:
  com.google.android.gms.cast.framework.internal.CastDynamiteModuleImpl` -> `Error fetching CastContext.` -> retry ~20/s.
  **The real cause is in the full exception:** the class was searched `on path: DexPathList[[zip file
  ".../com.google.android.gms-.../base.apk"]]`, i.e. in **Google Play services**, not GmsCore. The class does exist in
  GmsCore (`classes3.dex`), but with real Play services installed side by side, 0.3.13.2's DynamiteContextFactory targeted the
  hardcoded `com.google.android.gms` package. **Fixed by [ReVanced/GmsCore#308](https://github.com/ReVanced/GmsCore/pull/308)
  ("Target own package for side by side installations", names the YT Music / DynamiteContextFactory issue), shipped in
  v0.3.13.3.250932** (pre-release because the patch's GmsCore check doesn't handle the `-user` suffix; the note says
  ignore any downgrade prompt). Installed 2026-12-23 in place (`...-250932006-user-signed.apk`, same cert SHA-256
  `d732e405...`, `adb install -r`, sign-ins kept). Result: module loads once ("Created and cached a new ClassLoader"),
  `MDX.CastSdkClient` 0 lines, YT Music 0.9 s CPU per minute in the background, whole-device log rate ~1,240 -> ~24 lines/s.
  The one-time "temp fix" line remains (descriptor missing; [microg/GmsCore#3554](https://github.com/microg/GmsCore/pull/3554)).
  Reported + resolved in [ReVanced/GmsCore#430](https://github.com/ReVanced/GmsCore/issues/430). Lesson: read the
  `DexPathList` in a ClassNotFoundException; it tells you which APK was searched. (My first read, "0.3.13.3 has no Cast
  change", was wrong: the release notes don't list the fixes, so compare tags with `/compare/A...B`.) Find such floods with
  `logcat -d -b main | awk '{print $6}' | sort | uniq -c | sort -rn | head` and map the pid via `am_kill`/`am_proc_start`.
- **Lesson: never run a long-lived `logcat -e <regex>` watcher.** The regex runs in the logcat client on every line, so a
  flood makes the watcher itself a heater. Rotation watcher v3 (`/data/adb/service.d/rotwatch.sh`) instead runs
  `busybox inotifyd <handler> /data/system/users/0:wy` (event-driven, 0 CPU idle). On a write to
  `settings_system.xml` it compares `settings get system accelerometer_rotation` with the last value and logs changes
  with the foreground activity to `/data/local/tmp/rotwatch/rot3.log`. Tested: an on/off toggle produced two lines.
  (SettingsProvider writes the file atomically via rename, so watch the folder for `w`/`y`, not the file.)
- Other steady costs, by design: software "Hey Google" keeps an `AudioIn` wakelock and the GSA hotword process running
  (s10-hey-google-software-hotword); `textcall_uplink`'s own `logcat -s SCallUI` used 29 min CPU in 4.8 days (fine).
- Snapchat's stuck "posting" notification with an endless progress bar: an app-side story upload that never finished
  (`com.snap.mushroom.startup.BackgroundService` startRequested), not the ROM.
- **XDA "banking works" posts (#944, 2026-12-20):** screenshots show Google Wallet + Play Integrity
  MEETS_BASIC/DEVICE/STRONG. On an unlocked S10 the TEE signs "unlocked" and patch 2023-03 (§17), so DEVICE/STRONG only
  comes from Tricky Store + a leaked keybox (forged hardware attestation); those keys get revoked. Not used here (§17).

## Battery: "drained overnight", empty usage chart, standby (2026-12-05)

**"Charged overnight, 9% at noon" = it never charged.** `dumpsys batterystats --history` (reset at the last unplug)
told the real story: unplugged 22:29 at 100%, 4.5 h of screen-on use to 28% by 03:00, then at 03:05 the charger
connected for **12 s** (`plug=ac -> usb -> none -> usb -> none`) and dropped. The phone sat at 28% all night. The same
flicker happened again at 12:36. Check the cable and port (lint in the USB-C port, another cable), and watch the bolt
for a minute after plugging in. Turn batterystats history into a timeline:

```bash
adb shell dumpsys batterystats --history > bshist.txt
# lines look like: "  12-05 03:05:38.123 028 status=charging plug=ac +plugged ... charge=903 ..."
# print every level change + status/plug/screen changes; charge= is the gauge's remaining mAh
```

Useful from the same dump:
- `charge=` per hour gives the real drain: 03:00-07:30 about 8 mA (excellent); later about 150 mA with the screen off.
  Overall 03:00-11:41 averaged 2.6 %/h on standby: high, partly the worn battery's gauge (`fg_asoc = 80`, i.e. ~80%
  health; `battery_cycle 3115`) correcting itself once the phone was used again.
- `dumpsys batterystats` > "Estimated power use": per-UID mAh. Here: Google app (u0a265) 174 mAh of **audio**, the
  software "Hey Google" listening while the screen is on (~35 mAh per screen-on hour); WhatsApp 157 (its
  `XmppLifecycleWorker` job held 28 min of wakelock); TikTok/launcher/Instagram = screen time. Map UIDs with
  `pm list packages -U`.
- Wake reasons: `dhdpcie_host_wake` (Wi-Fi) ~1000/h. wlan0 is in multicast group 224.0.0.251 (mDNS, `/proc/net/igmp`),
  so every device announcing itself on the LAN wakes the phone. Plus hundreds of `Abort: Disabling non-boot cpus
  failed` (failed suspends, kernel side) per night.
- The history only shows `+wake_lock` without names unless you turn on
  `dumpsys batterystats --enable full-wake-history` (turned on 2026-12-05 to catch the culprit; turn it off with
  `--disable full-wake-history`).
- `top` load average ~14 is **not** CPU use: 8 `tz_worker_thread`s + `scsi_srpmb_work`, `ree_time`, `tz_iwsock`
  (TrustZone/Kinibi) sleep in D state and count towards load. CPU was 75% idle.
- Old `dmesg` lines can look current: printk time stops during suspend. A `sec_bat_monitor_work ... level(100%)`
  line was from before the unplug.

**Battery screen: "Learning usage patterns..." forever and an empty Daily usage chart ("No app usage", 0%).** Not a
display bug: Device care (`com.samsung.android.lool`) logs `DC.BatteryUsageDaoImpl: Battery stats list is null or
empty` and `EventHistoryList.size() : 0`, and its `sm.db` tables `History` / `HistorySummary` have 0 rows. Device care
gets that data from **SDHMS** (Samsung Device Health Manager Service, `com.sec.android.sdhms`): its dex has
`SdhmsIntegrationWorker`, `SemBatteryStats`, `sdhms_batterystats_database_time_changed`. YuROM debloated the SDHMS
app (only `/system/framework/com.sec.android.sdhmssdk.framework-v1.jar` is left; `pm path com.sec.android.sdhms` is
empty, no `sdhms` binder service). Android's own batterystats is fine, so the dump above still works.

**Fixed 2026-12-05: SDHMS back as a systemless priv-app + an Xposed module that remaps its stale resource IDs.**
- **Where the APK came from.** YuROM's donor is `S942BXXU4ZZH6`. "Z" in that spot means a test/beta build, so no
  firmware site has it (public Android 17 builds start at `S942BXXU4BZI6`, Sept). No firmware dump has it either.
  The only Android 17 SDHMS is APKMirror's
  [1.0.0 (37), April 22, 2026](https://www.apkmirror.com/apk/samsung-electronics-co-ltd/samsung-device-health-manager-service/samsung-device-health-manager-service-1-0-0-release/samsung-device-health-manager-service-1-0-0-10-android-apk-download/),
  sha256 `c97b2ea9…0b2a56`. It's v3-signed with the same "Samsung Cert" as the ROM (SHA-1 `9ca5170f…3163`), so it
  installs as a real system app (`sharedUserId android.uid.system`, `persistent`, native libs stored + 16K aligned).
  The `privapp-permissions` XML on the ROM is enough: the two privileged perms it lacks (contacts
  `REQUEST_QUERY_COUNT`, weather `DATA_SERVICE`) are defined by other apps, and `enforce` only applies to perms from
  `android`. `adb install` is refused with `INSTALL_FAILED_REJECTED_BY_BUILDTYPE` (system-uid apps can't be user
  installs), hence the Magisk module `sdhms_system` (`system/priv-app/SamsungDeviceHealthManagerService/`).
- **Alone it crash-loops** (~20 restarts/min, all `FATAL EXCEPTION: SDHMS Handler Thread`,
  `NumberFormatException: For input string: "com.samsung.android.app.contacts"` in `Float.parseFloat` ← `o5.f1.B`).
  `dexdump -d` shows `o5.f1.B` = `getResources().getStringArray(0x0107008c)` + `parseFloat` on every item. On R37
  `0x0107008c` is `array/config_NotificationRealNamePackageList`; the float array it wants,
  `config_OverHeat_App_Display_Solution_Brightness_Value` `["1.00"]`, is `0x0107008d`. R8 inlines the framework's
  **private** resource IDs into the app, and aapt2 hands those out **alphabetically per type**, so any resource
  Samsung adds or removes shifts everything after it. A firmware APK only works against the framework-res it was
  built with. (`pm disable` doesn't stop a persistent crash loop: the state snaps back to default and AMS keeps
  restarting it. Roll back by `touch /data/adb/modules/sdhms_system/disable` + reboot. `persist.sys.disable_rescue`
  was already true, so Rescue Party couldn't escalate.)
- **Mapping the stale IDs.** 33 framework constants in the dex; plurals (`app_kills_*`, `ltb_warning_*`,
  `overheat_warning_*`) and the public style didn't move. For strings/arrays/integers, the intended name sits a few
  slots later with a shift that grows through the alphabet (+2 `app_kill_*`, +3 `cooldown_mode_toast_*`,
  +4 `ltb_kill_*`, +9 `overheat_*`, +15 `sdhms_nr_control_low_battery`, +12 `vzw_cooldown_mode_*`), confirmed by
  how the value is used: `0x7e` is split on "," with "-1" defaults = `config_High_Brightness_Mode_Plus_Value`;
  `0x183` is indexed as a float curve = `config_screenBrightnessNits` (the Backlight array is just 0,1,2…);
  integers `0x80`/`0x17a` go into `max(a, b, 255)` = `config_coverScreenBrightnessExtendedMaximum` (255) /
  `config_screenBrightnessExtendedMaximum` (486). Tools: `aapt2 dump resources framework-res.apk` (id→name) +
  `dexdump -d classes.dex`, look at the instructions after each `const v, #01xxxxxx`.
- **The module: `S10SdhmsResFix`** (Vector/LSPosed, scope `com.sec.android.sdhms` only; source + `build.sh` in
  `3_fixes/sdhms_resource_fix/`, APK `4_modules/xposed_modules/S10SdhmsResFix_v2.apk`). It hooks `Resources`
  `getText/getString/getStringArray/getTextArray/getIntArray/getInteger/obtainTypedArray` and swaps the 24 stale IDs
  for `getIdentifier(name, type, "android")`, only when the direct caller is SDHMS's own code (class loader check,
  so framework code in that process is untouched) and only on the outermost call (`getString` → `getText` would
  otherwise remap twice). Log: `/data/adb/lspd/log/`, lines `[S10SdhmsFix] 0x0107008c -> array/… = 0x0107008d`.
- **"SSRM Warning / Fails to parse DEFAULT policy XML. [I got it]" popup** after boot (v1). SDHMS's thermal
  policies are its assets `siop_default`, `ssrm_default`, `siop_model`: AES/CBC/PKCS5, IV = first 16 bytes, key =
  SHA-256 of the floating feature `SEC_FLOATING_FEATURE_SYSTEM_CONFIG_SIOP_POLICY_FILENAME`. R37's `/system` value is
  `siop_m1s_s5e9965` (vendor: `siop_beyond1_exynos9820`), but the assets only decrypt with `siop_m3q_sm8850`: this APK
  came off a **Snapdragon S26 Ultra**. So both policies fail and it shows a system alert (`TYPE 2009`). We keep them
  failing on purpose (an S26 Ultra thermal policy doesn't belong on the S10; the S10's kernel/vendor thermal control
  stays in charge, exactly as without SDHMS). v2 of the module only skips that dialog (matched by its title).
- **"Learning usage patterns…" next to the % stays for days: by design.** That's the time-left estimate (`dumpsys sdhms` > "SDHMS RUT ENGINE"). Phones use the daily engine `u4.f` (`u4.h`, per-drop, only for special device types): 8-slot history `date,count,sec-per-%`. `Q()` doesn't add samples while ≥5 slots are still `0001-01-01`, and new days only get data once <6 placeholders remain; `e()` returns -1 while >6 slots are empty. So a fresh SDHMS shows "Learning" for ~4-5 days, like a reset stock phone ([Samsung support](https://www.samsung.com/in/support/mobile-devices/why-battery-remaining-time-is-not-displayed-immediately-after-booting-in-galaxy-tab-a/)). `/data/system/rut_value.xml` missing is fine (optional override; falls back to the `rut_default` resource). No avc. Charging shows time-to-full because the battery service computes that from current.
- **Result:** `pkgFlags=[ SYSTEM … PERSISTENT ]`, `PRIVILEGED`, 0 crashes, SELinux Enforcing, no avc.
  SDHMS creates `sec_batterystats`, `sec_batterystats_ext`, `anomaly.db` in `/data/user_de/0/com.sec.android.sdhms/
  databases/`, logs `getSummarizedBatteryStats`, and Device care went from `EventHistoryList.size() : 0` to 10. The
  "Battery stats list is null or empty" line stopped. The daily chart fills from hourly snapshots, so give it a few
  hours of use. Non-fatal noise: `/sys/class/power_supply/battery/chg_type` ENOENT, HyPer HAL "resource not supported".
- Ideas from ExtremeROM/UN1CA (the user's chart worked there): they never mix builds. SDHMS ships from the same
  firmware as framework-res and is even smali-patched per chip
  ([UN1CA `target/r8q/patches/dvfs/…/SamsungDeviceHealthManagerService.apk`](https://github.com/salvogiangri/UN1CA/tree/sixteen/target/r8q/patches/dvfs/smali/system/priv-app/SamsungDeviceHealthManagerService)).
  We can't re-sign a platform app, so we patch at runtime instead.

## Galaxy Store apps that do work

Good Lock + NavStar install from Galaxy Store, so the store does serve some apps to "S10 + Android 17". Photo Editor, Studio and the language packs it does not. Careful: "compass" apps found by web search are third-party (one had ads and a paywall; `com.ais.compassone.galaxy` is region-locked). **Samsung's compass lives in the Tools edge panel** (Edge panels themselves are in One UI Home here); YuROM leaves out other firmware-only apps by design (INSTALLATION_EN.md: "Quick Share, Routines, Edge panels and similar are not included"). `pm list packages` has no edge/cocktail package at all. ExtremeROM shipped them. They need platform signing, so sideloaded APKs usually fail. Ask the dev to include them.

## Screenshots and the compass panel

- **Quick panel tiles (One UI 9):** SystemUI owns `Settings.Secure sysui_qs_tiles` and writes it back ~10 ms after any
  `settings put` (even as root), dropping what you added. Add tiles with the panel's Edit (pencil) button instead.
  Samsung's full lists are in SystemUI.apk strings `sec_quick_settings_tiles_default` / `sec_quick_settings_tiles_stock`
  (`aapt2 dump resources SystemUI.apk`), with a spec-to-package map (e.g. `AllShareCast` = Smart View
  `com.samsung.android.smartmirroring`, `ScreenRecorder` = `com.samsung.android.app.smartcapture`). **Take screenshot** is the
  built-in `ScreenCapture` tile. YuROM R34 lacks the apps behind Smart View, Screen recorder (Samsung Capture), Quick Share,
  Link to Windows, Modes and Routines and Secure Folder, so those tiles never appear; they can be added as Magisk
  /system/app modules like the other firmware APKs (Secure Folder needs Knox, which root has tripped).

- Screenshot: Power + Volume Down. Gesture: **Palm swipe to capture** (`settings get system surface_palm_swipe` = 1),
  a sweep with the little-finger edge of the hand across the whole screen (it is not a 3-finger swipe). If palm detection
  fails on the port, use Good Lock **RegiStar** (back-tap = screenshot) or **One Hand Operation+**.
- Edge panels are part of One UI Home here (`com.sec.android.app.launcher ... edgepanel`), not a separate app. The
  compass is the **Tools** panel (not Weather/Reminder). **Not present on YuROM R34** (only Apps/Weather/Reminder-type panels are listed). Use Google Maps' compass or an ad-free compass app, and ask the dev to include Tools.
- No 3-finger-swipe screenshot on One UI. Closest built-in options: RegiStar back-tap or One Hand Operation+. Third-party 3-finger apps need Accessibility (full screen access), so pick carefully.

## Side key and Bixby key

- **Long-pressing the side key doesn't show the power menu:** not a bug. One UI's default is the AI assistant
  (`global function_key_config_longpress_selected_item=long_press_ai_agent_app`). Fix: Settings > Advanced features >
  Side button > Press and hold > **Power off menu**. Side key + Volume Down always opens the power menu.
- **The Bixby key does nothing:** YuROM (ported from a phone without one) has no Bixby app or setting, and the key is
  unmapped. `getevent -lt` shows it as `/dev/input/event8 (gpio_keys): EV_KEY 02bf` (scancode 703), and gpio_keys uses
  `/system/usr/keylayout/Generic_internal.kl`, which has no `key 703` line. Fix: Magisk module `bixby_key_assist`
  overlays a copy of that file plus `key 703   ASSIST`, so the key opens the **default assistant**. You need
  Gemini/Google installed and set as the digital assistant. The ROM ships none (`cmd role get-role-holders
  android.app.role.ASSISTANT` is empty, and logcat shows `assistantAvailable = false`). **Verified:** with Gemini installed and set as default, the Bixby key opens Gemini. Tried `VOICE_ASSIST` to open it listening: the Google app logs `No activity found for intent` (it no longer has the old voice-search activity), so nothing opens. Keep `ASSIST`.

## The TWRP the dev links

YuROM's README points to a Google Drive with a `TWRP` folder per model: the **official twrp.me 3.7.0_9-1**
(`.img` + `.img.tar`, README_EN.md, OFFICIAL_DOWNLOAD.url). That is the same TWRP that bootlooped here while the
phone still had ExtremeROM's f2fs data and partitions. XDA users say to flash **vbmeta** with it (we did, and it
still looped). The ExtremeXT TWRP plus the patched installer is what worked.

---

## Troubleshooting table

| Symptom | Cause | Fix |
| --- | --- | --- |
| TWRP splash, then off, looping | official TWRP vs this device | ExtremeROM/ExtremeXT TWRP |
| `compatible recovery BusyBox is required` | no `/sbin/busybox` | patched installer (busybox fallback) |
| `failed to unmount /vendor` + error 1 | `/data` is f2fs | change Data to EXT4 |
| `Unexpected vendor partition size` | ExtremeROM repartition | hotfix size check `-ge`, or stock firmware with `CSC_` |
| `A G973F HWC1-base (revision G) or newer bootloader is required` | old bootloader | flash stock G973FXXSGHWC1 or newer |
| `Source image mismatch` | `/data` not empty | format Data first |
| First boot restarts 5-6 times | first-boot setup | wait |
| Loops after battery died | broken `/data/apex/active` | APEX guard module, or TWRP delete its contents |
| adb shows `unauthorized` during a loop | no prompt before the UI | wait for setup; tap Allow + Always |
| `adb pull /data/...` fails in Git Bash | path conversion | `export MSYS_NO_PATHCONV=1` |
| No call recording, `ro.csc.sales_code` empty | optics/prism never mounted, props unset | vendor fstab entries + `omc_region_fix` module |
| `SemCscFeature: files does not exist from null` | `mdc.system.path` unset | set it to `.../<CSC>/conf/system` |
| `can't create /vendor/etc/...: Read-only file system` after remount | `/vendor/etc` is an overlayfs | write via a second mount of the vendor block device |
| QS Mobile data tile does nothing | telephony publishes active data sub -1 | `data_tile_fix` module (`service call telephony.registry 30 i32 1`) |
| Galaxy Store "not compatible with your phone's operating system" | no store listing for S10 + Android 17 | bundle the app / install an APK |
| Voice styles / language packs empty | stub app, Samsung TTS missing | ROM must bundle the full apps |
| ~5 s pause before every Confirm-PIN screen | missing `ISehEngmode` HAL, 5 s getService poll | ROM fix needed (reported) |
| Screen dims to near-black while scrolling | HDR mode: donor targets 976 nits, panel max 400 | RRO `config_sdrHdrMapHdrNits` = SDR map (module `hdr_dimming_fix`) |
| Headset never auto-reconnects after reboot | Samsung root check in libbluetooth_jni deletes bonds | patch `b.eq`->`b` (BluetoothLibraryPatcher API 36 pattern) |
| Screen goes dark in direct sun (bar high) | sunlight HBM sends values beyond the S10 driver range (r7 still: HBM at 5000 lux) | RRO `config_autoBrightnessHbmAmbientLux` = 100000 (HBM off): module `sunlight_hbm_fix` (r7) |
| Screen black in sunlight, won't wake | Accidental touch protection + IR-blinded proximity sensor | turn off Accidental touch protection |
| "Process system isn't responding" right after boot | heavy first minutes (load 15+) | tap Wait; only worry if it repeats |

## Lessons

### How to decide: real fixes, not workarounds (2026-12-23)

The YT Music heat loop (§24) went through three wrong answers before the right one: "swipe it away", "use the stock app",
then a multi-step ReVanced mount install. The real fix was an official update that already existed. Rules from that:

1. **Root cause first.** Read the whole error, not its first line. The `DexPathList` inside the ClassNotFoundException named
   Google Play services' APK, and that one path explained everything.
2. **Verify claims in code, not in release notes.** "v0.3.13.3 has no Cast fix" came from notes that list no fixes at all.
   `https://api.github.com/repos/<owner>/<repo>/compare/<old>...<new>` showed PR #308, which names the exact bug.
3. **The smallest real fix wins:** an official update beats our own module, and our own module beats a pile of workarounds.
   Only offer a workaround as a stopgap, and say it's one.
4. **Ask people who report it working** (forum users, maintainers) what they did before judging it. They may know something
   new. Keep only the hard limits we set ourselves (no keybox acquisition, §17).
5. **Report upstream with evidence, then report back the fix** (issue + follow-up comment), so others benefit.
6. **Say plainly when an earlier answer was wrong**, and fix the notes.

### Don't give up early: what it looked like on this phone

Three times something looked "impossible" or "the dev's problem" and wasn't. What worked each time:

| Looked like | First (wrong) conclusion | What found the real answer | Result |
| --- | --- | --- | --- |
| Settings > Language packs empty | "Galaxy AI needs the newer NPU, impossible on S10" | The user found **ExtremeROM issue #462** (S20 Ultra, same symptom, fixed by "installed TTS pack"). That led to logging the Settings screen: `com.samsung.android.intellivoiceservice does not exist` | Installed the missing app, full list, packs download, voice typing works |
| Text call: caller hears nothing, audioserver crashes | "ROM bug, keep Text call off, report it" | No public report, so traced it: the app's dex (what it plays), the tombstone, then `llvm-objdump` on the crashing library at the exact address. Found the `VOICE_TX` branch and a null `TELEPHONY_TX` lookup | Uplink proven impossible by the HAL's own log (`un-supported output`), and a one-instruction patch stopped the crash, so Live translate stays up |
| Text call replies never reach the caller | "S10 audio HAL can't, impossible" | User asked to search what others know: found **gsm2sip** (same SoC, injects into the ABOX DSP); copied its routing + kernel module, and ran every test as an on-phone script because adb drops during calls | A tone played into a live call reached the other phone; then Text call replies themselves (uplink reads SIFS0 while RDMA0 plays, undo the TX mute) |
| Call history transcript button does nothing | (it looked dead) | Logged the tap: `ActivityNotFoundException ... CallAssistViewerActivity` | Installed Call Services, transcripts open |

How to work a stuck problem on a port ROM (in order):
1. **Reproduce while logging** (`adb logcat -c`, do it, `adb logcat -d`), plus `/data/tombstones` for native crashes.
   Grep for `ActivityNotFoundException`, `does not exist`, `Package not found`, `Fatal signal`, `denied`.
2. **Search the symptom and the exact log line** on XDA, GitHub issues of the ROM *and its parents/siblings*
   (ArtisanROM, ExtremeROM, UN1CA, also archived and closed issues), Samsung Community, Stack Overflow.
3. **Compare with a ROM where it worked:** list what it ships (`git/trees/<branch>?recursive=1` via the GitHub API,
   no clone needed), read its patches and props. Missing system apps are the most common cause on ports.
4. **Read the code at the failure:** dex string search for the log message, then the method's calls and constants.
   For native code, the NDK has `llvm-objdump` / `llvm-readelf`.
5. **Fix what can be fixed,** even if the root cause is hardware: a Magisk module (system app, overlay, patched lib),
   always reversible, with the original kept. Write the proof when something is truly impossible.

- **Read the installer before guessing.** Every error was one `abort` line in `update-binary` /
  `install.sh`. Grep the message, read the check, and the cause is right there.
- **Hash the downloads** against the hashes inside the installer before blaming anything else.
- **With adb in recovery, look instead of asking:** `getprop`, `/proc/mounts`, partition sizes,
  `tune2fs -l`, which processes use a mount.
- **A firmware APK only runs on the framework-res it was built with.** R8 inlines the framework's private resource
  IDs, and aapt2 numbers them alphabetically per type, so they shift between builds of the same One UI version. Check
  with `dexdump -d` (the `const #01xxxxxx` before each `Resources` call) against `aapt2 dump resources framework-res.apk`.
  A platform-signed app can't be re-signed, so fix the mismatch at runtime (Xposed remap by name), see
  "Battery: drained overnight…" (SDHMS).
- **Back up a partition before writing it** (`dd` to a file, pull it to the PC), and verify every
  write with `sha256sum` against the source.
- **A "bootloop" on a fresh ROM's first boot may just be setup.** Check `persist.sys.boot.reason.history`
  before tearing things apart.
- Findings for the YuROM devs are in `D:\OS\S10 custom rom\6_notes\YUROM_GITHUB_REPORT_NOTES.md`.
- **Reported on XDA ([thread 4805709](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/), pages 35-36; post links are `.../post-<id>`, copied from each post's share icon):** [#681](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90822509) main report (installer, CSC/OMC, data tile, Galaxy Store, first boot); [#684](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90822527) gesture hint (later corrected: NavStar); [#690](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823381) the 5 s Confirm-PIN lag (ISehEngmode); [#692](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823464) sunlight black screen + Tools panel/Quick Share/Routines request; [#693](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823467) request to bundle language packs, Samsung TTS, Photo Editor, Studio, Semantic Core; [#694](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823502) HDR dimming while scrolling (976 vs 400 nits) + adb workaround. [#695](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823566) Bluetooth pairings lost at reboot; [#696](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823583) sunlight darkening (HBM out of range) + fix; [#700](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823652) Bluetooth FIXED (BluetoothLibraryPatcher API 36 pattern). [#701](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90823678) update to #694 (real HDR fix = RRO overlay) + Bixby key unmapped / no assistant + fix. [#706](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825076) (2026-11-19): missing Samsung apps (Language packs = Intelligence Voice Services, call transcripts = Call Services, TTS), the VOICE_TX audioserver crash patch, and Text call + Live translate reaching the caller through the ABOX uplink (credit gsm2sip). [#708](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825159): reply to 67IJUSTBIPED (#707, "app not installed"): ASKS -3001 + how to install as a Magisk /system/app module, and a correction to #706 (Live translate stays one-way because of the listener loop). [#710](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825186): how to build a Magisk /system/app module (by hand and with the Python script), for 67IJUSTBIPED (#709). [#711](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825193): update to #708, Live translate works both ways (ghost filter); Bluetooth still one-way. [#714](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825231): reply to DODO51 (in French): missing Samsung apps for voice input / call assist, accidental touch protection. [#715](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825281) (2026-11-19, `github_issues/xda_post_18_data_tile_freeze_rtts.txt`): the RealTimeTokenService 5 s freeze + `rtts_stub`, data_tile_fix v2, textcall_uplink v8. [#716](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825292) (`github_issues/xda_post_19_missing_apps_request.txt`): table of missing Samsung apps with working versions (Smart View + Nearby Service, Capture, Quick Share, Routines, Link to Windows, IVS, Call Services, TTS), request to bundle them. [#867](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90842397) (2026-12-02, posted by Claude via Claude in Chrome on request, `github_issues/xda_post_21_r7_experience_fixes.txt`): r7 experience in plain language - no-wipe upgrade (rooted users: restore stock boot/vendor cil first), what r7 fixed, still broken + fixes (power long-press Bixby crash, 31.0 mappings for off-charging/Wi-Fi sharing, close_range hotspot, prism/optics for call recording/Live translate, Text call audioserver patch, SLocation, Samsung Tools compass, BT earpiece hiccup, call screening impossible), dead-SD-card warning, wish list. [#865](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90841689) (2026-12-02, posted by Claude via Claude in Chrome on request, `github_issues/xda_post_20_r37_hotspot_charging_root_fixes.txt`): R37 r6 hotspot (close_range kernel patch), Wi-Fi sharing, off-mode charging (489 dead SELinux mappings), Magisk 31 on R37, Engmode stub. **Rewritten 2026-12-03** in plain language (what you see / why / fix, tech in spoilers, r7 status line): `xda_post_20_..._v2.txt`. [#866](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90842343) app compatibility, **rewritten + corrected 2026-12-03** (`xda_post_12_app-compat-play-integrity_v2.txt`): the four checks apps do (root, dev options, Play Integrity, TEE bootloader state), the BASIC-from-genuine-TEE correction, and dev asks (guard the PlayIntegrityHooks NPE, a Settings toggle for `persist.sys.unica.pif`, keep the build stock-looking); the keybox-source sentence was removed. [#870](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843374) (2026-12-03, `xda_post_22_reply_recentbeam.txt`): reply to Recentbeam only (#868, TWRP "Cannot read ..._DATA_1of6.zip" = read failure, not corruption: the installer says "Corrupt or mismatched" for a bad hash; OTG/microSD/sha256sum test). [#871](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843387) (2026-12-03, `xda_post_23_integrity_box_report.txt`): separate Integrity Box / Meow stack report (§18: TEESimulator debug inject loop, stacked hooks, ReZygisk mda.sh 4.3 GB, Play Protect HIGH_RISK, still BASIC only, guide's one-of-each rule, Integrity Box left `persist.sys.unica.pif=true`; plus [Integrity-Box PR #27](https://github.com/MeowDump/Integrity-Box/pull/27): `skip`/`safemode` flags re-created on install give BASIC only, both present on my phone; [PR #34](https://github.com/MeowDump/Integrity-Box/pull/34): log growth, 15-min wake-ups, unvalidated keybox installs). #866 links #871. One topic per post: replies and reports go in separate posts. Cross-posts: [reply in "Integrity-Box from MeowDump good or not?"](https://xdaforums.com/t/integrity-box-from-meowdump-good-or-not.4781907/post-90843389) (`xda_post_24_integritybox_good_or_not_thread.txt`) and a [comment on the Authy-integrity gist](https://gist.github.com/ngocdangrby/e9a515956207c94122615ad7d56126d8#gistcomment-6508279) (`gist_comment_authy_integrity.md`; every success there relies on a not-yet-revoked keybox). The Reddit thread r/Magisk "f*ck IntegrityBox by MeowDump" could not be read from the browser/agents (blocked). [#872](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843511) (2026-12-03, `xda_post_25_faceservice_crash.txt`): `com.samsung.faceservice` (Gallery face detection, not face unlock) SIGSEGV in `TfLiteInterpreterGetInputTensor`: null interpreter, the model fails to load on the Exynos 9820. #871 edited the same day with the stock-ROM misdetection and the AutoPilot log growth. [#875](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843526) (2026-12-03, `xda_post_26_reply_msultaan_android_auto.txt`): reply to msultaan (#873, Android Auto from the Play Store "doesn't work"). On R37 r7 `com.google.android.projection.gearhead` is not in the ROM (stock One UI ships it built in), so the Play Store copy runs as a normal app. Steps given: grant permissions, Maps + Google app, a data USB cable, File transfer USB mode, USB before wireless, a logcat command. Asked the dev to ship it as a system app if it was debloated. Not tested with a car. [#877](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90843590) (2026-12-03, `xda_post_27_reply_msultaan_android_auto_fix.txt`): tested fix for msultaan #876 (screenshot "Android Auto isn't part of your phone's operating system"), with the `android_auto_systemizer_v2.zip` module attached (§19). Open: #874 nogizaka (G970N S10e Korea, unofficial) says Dual Messenger does nothing. Long posts go in via the Windows clipboard (`Set-Clipboard`, then select the BB code textarea and Ctrl+V) so the text matches the file exactly. Note: XDA post numbers shift when posts are deleted (my posts are now one lower, e.g. #715 = post-90825281); always link by post id. All linked numbers here were re-read from the live thread on 2026-12-04. Posting through the browser: XenForo editor -> `XF.Element.getHandler(jQuery(textarea[name=message_html]), "editor").ed.bbCode` (toggle, getTextArea), set the BB code, click "Post reply". [#713](https://xdaforums.com/t/rom-port-yurom-ultra-v35-one-ui-9-android-17-galaxy-s10e-s10-s10-exynos.4805709/post-90825222): update, Text call and Live translate also work over a Bluetooth headset (inject the headset mix SIFS2). DODO51's post (S10+ G975F): 13 issues incl. Galaxy AI call/message assist, voice input in Settings search, accidental touch protection, auto brightness, double tap to wake, off-charging screen. Other users: #697-#699 (67IJUSTBIPED) battery drain, min CPU stuck at 502 MHz. Another user (#683) confirmed the store problem and reported weak signal with greyed data arrows outdoors (not yet checked here).
- **Repo lineage:** `ArtisanROM/ArtisanROM` (the original, multi-device, UN1CA-based, Issues on) -> `S10Portt/ArtisanROM` (the S10 port, branch `port/exynos9820-s10`) -> `yuefdev/YuROM-Ultra` (YuROM releases). GitHub disables Issues on forks by default, so YuROM bugs go to XDA. Only take a bug upstream to ArtisanROM if it is in shared code, not the S10 port.
- **Writing XDA posts (checklist, learned the hard way):** one BBCode post with a `[SPOILER]` per finding; **every name in the
  credits gets a link** (the repo, the issue `#462`, the tool, and the earlier post `.../post-<id>` from the post's share icon);
  every `#NNN` reference is a link (never invent a post number); hand over the whole post as one copy-paste block (it gets
  pasted over the old one in Edit) and keep a copy in `github_issues/xda_post_*.txt`; after posting, record the post link here.
  Example of a correct credits line (#707): `Thanks to pulpoff ([URL=https://github.com/pulpoff/gsm2sip]gsm2sip[/URL]), the
  ExtremeROM team ([URL=https://github.com/ExtremeXT/ExtremeROM/issues/462]#462[/URL]) and 3arthur6
  ([URL=https://github.com/3arthur6/BluetoothLibraryPatcher]BluetoothLibraryPatcher[/URL], see my [URL=.../post-90823652]earlier post #701[/URL]).`
- **YuROM's GitHub has Issues turned off** (no Issues tab, `/issues/new` gives 404), so bug reports go to the XDA thread. Make one BBCode post with a `[SPOILER]` per finding (`github_issues/xda_post_bbcode.txt`); pre-filled `/issues/new?title=..&body=..` links only work where Issues are on.
