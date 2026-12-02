# Play Integrity and hardware key attestation: how to find out why a rooted phone gets the verdict it gets

Written 2026-12 while building **Integrity Inspector**, a read-only Magisk module, for a Galaxy S10 on a custom Android 17 ROM
(see [samsung-s10-custom-rom-yurom.md](samsung-s10-custom-rom-yurom.md) §17). This note covers the general method. It applies to any
Android 12+ phone.

## The one rule that explains almost everything (Android 13+)

Google's [verdicts page](https://developer.android.com/google/play/integrity/verdicts):

| Label | Android 13+ requirement |
|---|---|
| `MEETS_BASIC_INTEGRITY` | only that the **attestation root of trust is provided by Google**. The bootloader may be unlocked. |
| `MEETS_DEVICE_INTEGRITY` | **hardware-backed proof the bootloader is locked**, and a certified manufacturer image |
| `MEETS_STRONG_INTEGRITY` | DEVICE plus **OS and vendor patch levels from the last 12 months** |

The optional BASIC and STRONG labels are returned only to apps **installed from Play** (licensed).
"Hardware-backed proof" means a **key attestation**: a certificate chain the TEE signs, containing a `RootOfTrust` with
`deviceLocked`, `verifiedBootState` and the verified-boot key, plus the OS, vendor and boot patch levels.
Nothing in Android userspace (kernel, props, Magisk, Zygisk) can change what the TEE signs.

So on Android 13+:
- **BASIC** = "is this phone's attestation key genuine and not revoked?" A rooted, unlocked phone with its original TEE key passes.
- **DEVICE** = "does the TEE say *locked*?" An unlocked bootloader always fails, whatever the props say.
- **STRONG** = DEVICE plus patches under a year old, *as attested by the TEE*. An end-of-life phone fails forever.

## Property mismatch vs attestation failure: don't confuse them

Rooted phones usually *mask* boot state in userspace: `ro.boot.verifiedbootstate=green`, `ro.boot.flash.locked=1`, `warranty_bit=0`.
Custom kernels often rewrite even `/proc/cmdline` (`CONFIG_PROC_SPOOF_CMDLINE`, `fs/proc/cmdline.c`, `process_flag(FLAG_REPLACE, "androidboot.verifiedbootstate=", "green")`).
These masks only matter to apps that read props. To see the truth, ask the TEE:

```java
// run inside an app, or via app_process (see below)
KeyGenParameterSpec spec = new KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
    .setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1"))
    .setDigests(KeyProperties.DIGEST_SHA256)
    .setAttestationChallenge(randomBytes).build();
KeyPairGenerator g = KeyPairGenerator.getInstance("EC", "AndroidKeyStore"); g.initialize(spec); g.generateKeyPair();
Certificate[] chain = keyStore.getCertificateChain(alias);   // leaf first; parse OID 1.3.6.1.4.1.11129.2.1.17
```

Parse `KeyDescription` (schema: [AOSP attestation](https://source.android.com/docs/security/features/keystore/attestation#schema)):
the AuthorizationList uses **high tag numbers** (`[704]` rootOfTrust, `[705]` osVersion, `[706]` osPatchLevel, `[718]` vendorPatchLevel,
`[719]` bootPatchLevel, `[709]` attestationApplicationId), so your DER reader must handle multi-byte tags.
`verifiedBootState`: 0 Verified (green), 1 SelfSigned (yellow), 2 **Unverified (orange; key = 32 zero bytes)**, 3 Failed (red).
attestationVersion 3 = Keymaster 4.0, 4 = 4.1, 100-500 = KeyMint 1-5.

Then check:
1. Every signature in the chain verifies against the next certificate.
2. The root's public key is a Google root ([list](https://developer.android.com/privacy-and-security/security-key-attestation#root_certificate)).
   All the RSA roots share one key. Since 2026-02-01 RKP devices chain to the new **ECDSA P-384 "Key Attestation CA1"** root.
3. No chain serial appears in `https://android.googleapis.com/attestation/status` (keys are lowercase hex `getSerialNumber().toString(16)`,
   status `REVOKED`/`SUSPENDED`, `Cache-Control: max-age=86400`). Compare in base 16: some factory serials contain only digits.

## Running Java against the keystore from a root shell (no APK)

```
javac --release 11 -cp $SDK/platforms/android-37.0/android.jar -d classes src/*.java
java -cp $SDK/build-tools/37.0.0/lib/d8.jar com.android.tools.r8.D8 --release --min-api 31 \
     --lib $SDK/platforms/android-37.0/android.jar --output out $(find classes -name '*.class')
adb push out/classes.dex /data/local/tmp/x.dex
adb shell 'CLASSPATH=/data/local/tmp/x.dex app_process /system/bin my.pkg.Main'
```
- `app_process` skips ActivityThread, so register the provider first:
  `Class.forName("android.security.keystore2.AndroidKeyStoreProvider").getMethod("install").invoke(null)`.
  Hidden-API enforcement is not active for app_process.
- It works as `shell` (aaid = `com.android.shell`) and as Magisk root (aaid = `AndroidSystem`).
- `android.database.sqlite` also works here. Use it on a *copy* of an app DB, e.g. the GSF ID in GMS `gservices.db`.
- From Git Bash, set `MSYS_NO_PATHCONV=1` or the device paths get mangled.

## Getting the live verdict without your own Cloud project

Decrypting a Play Integrity token needs the requesting app's Google Cloud project, so drive an existing checker:
the open-source **Play Integrity API Checker** (`gr.nikolasspyr.integritycheck`, install from Play so it is licensed).
With `uiautomator dump`: tap `id/check_btn`, poll `id/basic_integrity_icon` / `device_` / `strong_` `content-desc` (Unknown / Pass / Fail),
then tap `id/json_response` and read the dialog's text node. It holds the full decoded JSON (`deviceRecognitionVerdict`, `sdkVersion`,
`appLicensingVerdict`, `playProtectVerdict`, `appAccessRiskVerdict`). Unescape `&quot;` and `&#10;`.
After `am force-stop com.android.vending` the next request can return `NETWORK_ERROR (-3)` for a few seconds. Wait and retry.

## Things learned the hard way

- On Android 13+ the Play Store process makes the attestation (`Finsky: Integrity key attestation record generated successfully`).
  Classic "Play Integrity Fix" Build spoofing in DroidGuard (`com.google.android.gms.unstable`) no longer decides BASIC.
- **Keybox modules can break BASIC.** Tricky Store-type modules that target `com.android.vending` with an AOSP *software* keybox swap a
  genuine Google-rooted chain for a flagged one, which removes the only thing BASIC needs.
- Some vendors' TEEs **ignore the boot header and build props for patch levels.** The Samsung S10 TEE signed 2023-03 although the boot header said
  2026-08 and `ro.build.version.security_patch` said 2026-08-05. Never "fix" patch levels by editing headers or props: it doesn't change the
  attestation, and a later rollback can make keystore keys (and FBE user keys) unusable.
- A leaked keybox gives DEVICE/STRONG for days until Google revokes it. That is forgery, and a treadmill.
- `ro.boot.*` props, `/proc/cmdline` and even the kernel can all lie. The TEE-signed `RootOfTrust` is the only boot-state source to trust.
- A Magisk module with `action.sh` gets an **Action** button (Magisk 28+). Magisk may start it with a relative `$0`, so fall back to the absolute module path.
- Boot snapshots (`service.sh`) can run before the first unlock: `/data/data` stays credential-encrypted until `sys.user.0.ce_available=true`.

## Ecosystem status (2026-12)
Active: PlayIntegrityFork v19, TEESimulator v4.0 (keybox mandatory), TrickyStoreOSS v3.1.0, ZygiskNext 1.5.3, NeoZygisk 2.4.
Gone or abandoned: chiteroman/PlayIntegrityFix (404), 5ec1cff/TrickyStore closed source. Every "DEVICE/STRONG on unlocked" route needs a
valid keybox, i.e. forged attestation.
