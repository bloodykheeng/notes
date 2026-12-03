# Bluetooth earbuds pair but say "Couldn't connect" (Windows 11)

Fixed 2026-12-03 on my laptop. Hardware: Intel Wi-Fi 6 AX201 (Bluetooth `USB\VID_8087&PID_0026`), Windows 11 26H2 build 26300. Headset: oraimo BoomPop Pro, which uses a JieLi (JL) chip.

## Symptoms

- In **Add a device**, clicking the headset closes the window. The headset then shows "Couldn't connect".
- After pairing, the headset sits under **Other devices**, not **Audio**.
- Right-click > Properties > Services in Devices and Printers does nothing.
- None of my other headsets worked either (AirPods Pro, oraimo SpaceBuds N).

## How I found the cause (PowerShell)

```powershell
# 1. Which devnodes did pairing create? Here: only SPP (COM port) and a vendor JL_SPP. No A2DP or HFP.
Get-PnpDevice | ? InstanceId -match '<ADDR-no-colons>' | select Status,Class,FriendlyName

# 2. Pairing and SMP errors
Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=(Get-Date).AddMinutes(-30)} |
  ? ProviderName -match 'BTH' | select TimeCreated,Id,Message

# 3. Did ANY headset ever get audio devnodes? (110B = A2DP sink, 111E = hands-free). Here: none.
Get-PnpDevice | ? InstanceId -match 'BTHENUM\\\{0000(110B|111E)'

# 4. Kernel-PnP log: Windows set up only the SPP children. It never tried audio.
Get-WinEvent -LogName 'Microsoft-Windows-Kernel-PnP/Configuration' -MaxEvents 400 |
  ? Message -match '<ADDR>'
```

To read which services the headset advertises, decode the SDP records under `HKLM\SYSTEM\CurrentControlSet\Services\BTHPORT\Parameters\Devices\<addr>\CachedServices`. Look for the UUID16 pattern `0x19 HH LL`. The headset listed A2DP sink, AVRCP, HFP and SPP, so the headset was fine.

## What it was

Windows' own Bluetooth stack (`bth.inf`) had been updated (15 Nov 2026), but the Intel Bluetooth driver was still **22.240.0.2 from June 2023**. With that pair, Windows set up only the serial profiles and never the audio profiles.

**Fix:** install Intel's current driver, version 24.80.0.2:

- Package: `BT-24.80.0-64UWD-Win10-Win11.exe`, 61.1 MB.
- Source: [Intel download 18649](https://www.intel.com/content/www/us/en/download/18649/intel-wireless-bluetooth-drivers-for-windows-10-and-windows-11.html).
- Before installing, check the SHA512 against the page and check the Authenticode signer is Intel Corporation.

Then reboot (Windows also installed KB5137006 and KB5132057 that day), remove the headset and pair it again. Afterwards it gets `Headphones (oraimo BoomPop Pro)`, `Headset (...)`, `Hands-Free`, and `Avrcp Transport` devnodes.

## Then: dual-device mode, the phone gets no sound (Rainmeter visualizer)

The earbuds were connected to both the laptop and the phone (oraimo dual-device mode). The phone showed them connected and active, and its A2DP stream was really running (`dumpsys media.audio_flinger`: the output thread was not in standby on `AUDIO_DEVICE_OUT_BLUETOOTH_A2DP`). But the earbuds played nothing from the phone.

- **Cause:** a **Rainmeter visualizer skin** (`Plugin=AudioLevel`, `Port=Output`). It keeps an **ACTIVE audio session on the default output at peak 0.000**, a silent stream. To the earbuds, the laptop is always "playing", so they never switch to the phone.
- **What triggers it:** any pause on the phone. The phone log shows `btif_a2dp_on_suspended` / `A2dpStateMachine: stopped playing`. One example is opening the WhatsApp status editor, which plays the video muted. The earbuds then fall back to the laptop's silent stream and stay there when the phone starts again.
- **Finding it:** enumerate WASAPI sessions per render endpoint with `IAudioSessionManager2` + `IAudioSessionControl2` (state, pid) + `IAudioMeterInformation` (peak), via PowerShell `Add-Type`. A session that is ACTIVE at peak 0 is a "false playing".
- **Real fix: Rainmeter 5.0** (tested with 5.0.0.5363 RC2, 15 Nov 2026, [GitHub releases](https://github.com/rainmeter/rainmeter/releases)). Rainmeter 4.5.28 (latest stable) has the bug.
  - Upstream it's [rainmeter#290](https://github.com/rainmeter/rainmeter/issues/290) ("Visualizer (Plugin=AudioLevel) prevents automatic sleep with USB Speakers"). `powercfg /requests` showed "An audio stream is currently in use" there. It was fixed in the 5.0 pre-release (Sept 2026; commit "AudioLevel: Use event driven loopback capture", 7 Oct 2026). I confirmed it also fixes the Bluetooth dual-mode case: [my comment](https://github.com/rainmeter/rainmeter/issues/290#issuecomment-7390599271).
  - In commit `2a90c1a4` (June 2026) AudioLevel became a built-in measure, `Library/MeasureAudioLevel.cpp`. It does event-driven `AUDCLNT_STREAMFLAGS_LOOPBACK` capture only. Old skins with `Measure=Plugin`/`Plugin=AudioLevel` keep working.
  - 5.0 also adds `OnAudioStartAction` / `OnAudioEndAction` options.
  - **Trap when testing:** on 5.0 the session list *still* shows Rainmeter as ACTIVE at peak 0. That's its loopback capture session, which the source itself excludes from "playback". Check `powercfg /requests` (elevated) instead. On 5.0 it showed no audio stream with the visualizer loaded.
  - User-tested 2026-12-03: TikTok, the WhatsApp status editor, and switching laptop YouTube ↔ phone all work. Each switch takes a few seconds, which is normal (the previous source has to suspend first).
  - Install: `Rainmeter-5.0.0.5363-RC2.exe /S /RESTART=1` (elevated). Skins and settings are kept. Signed by SignPath Foundation, and the SHA-256 matched the release asset digest.
- **Stopgap we used before 5.0** (now removed): a PowerShell watcher that ran `!ActivateConfig` for the visualizer only while another session was ACTIVE with peak > 0.0005, and `!DeactivateConfig` after 2 s of silence. Unloading the skin released the 4.5 stream.
- **How the earbuds switch (seen in the phone log, 2026-12-03 22:02):** when the second device starts playing, the earbuds send AVRCP **PAUSE** to the first one (`MediaSessionService: dispatchMediaKeyEvent pkg=com.android.bluetooth KEYCODE_MEDIA_PAUSE`). They switch only once the first device's A2DP stream really suspends. Two ways that fails:
  - **TikTok ignores it.** Android sends the pause to the last app with a media session (YouTube Music), not TikTok. So the phone keeps streaming and the laptop never gets a turn.
  - **The laptop releases too late.** Chrome pauses YouTube, but the stream (plus the visualizer) stayed open. By the time it closed, the phone had already "started", so the earbuds missed the switch. Pause and play on the phone fixes it. (Seen on 4.5 with the stopgap. On 5.0 the switch just takes a few seconds.)
- Also check the phone's Bluetooth music volume. It was 5/49, and these earbuds don't support AVRCP absolute volume, so the phone volume is all you get.

## Traps on the way

- **Two addresses.** Dual-mode earbuds show a classic address (audio) and a separate BLE address (used by Swift Pair and the vendor phone app). In my case `24:df:17:59:38:70` was classic and `24:df:17:f7:6a:1f` was BLE.
  - The new Add-device screen offered the BLE entry. BTHUSB event 29 ("Security Manager Protocol timeout") was against the BLE address.
  - Fix: use the classic wizard `C:\Windows\System32\DevicePairingWizard.exe`, or set **Bluetooth devices discovery = Advanced**, and pick the headphone icon.
  - Turn the phone's Bluetooth off first, because the vendor app holds the BLE link.
- **`BluetoothSetServiceState`** (BluetoothApis.dll, the API behind the Services tab) returned **87, ERROR_INVALID_PARAMETER** for A2DP, AVRCP and HFP, even elevated. Don't waste time on it when the stack never created the audio children.
- Win11 names the audio INFs `microsoft_bluetooth_a2dp.inf` and `microsoft_bluetooth_hfp.inf`, not `btha2dp.inf`. Their absence under the old names is not the problem.
- `pnputil /enum-drivers` lists only OEM drivers (oem*.inf), not inbox ones.
- BTHUSB event 18 ("cannot store link keys on the local adapter") is harmless.
- The laptop's DNS sometimes returns "No such host" on the first try (the download failed twice, then worked). Retry before you blame the server.
