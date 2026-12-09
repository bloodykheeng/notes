# Android app signing: one team key, and when to keep the key people already have

Android installs an update only if it is signed with the **same key** as the app already on the phone. A different
key gives "App not installed" (`adb`: `INSTALL_FAILED_UPDATE_INCOMPATIBLE: ... signatures do not match`). The only way
past it is to uninstall, and uninstalling deletes the app's data: anything not yet sent to the server is gone.

So the signing key is not a build detail. It decides **who can ship an update** and **whether the people using the
app will have to reinstall**.

## The rule

1. **Every build handed to anyone is signed with one team key**, whichever PC or Mac builds it. A Flutter project
   left on the template (`signingConfig = signingConfigs.getByName("debug")`) signs with the debug key of whoever
   builds it, so only that one machine can ever ship an update. Find out who signs before offering to build.
2. **Which key becomes the team key depends on whether people already use the app:**

| Situation | Team key | Why |
| --- | --- | --- |
| Nobody uses the app yet (pilot, first testers) | **Make a proper release key** now, before the first build goes out | Costs nothing; testers reinstall once at most. Letshego, 1 Dec 2026. |
| People use it daily, with work that can wait on the phone | **Keep the key their app already has**, even if it is one developer's debug key: share a private copy of that keystore | A new key makes every user send everything, sign out, uninstall, reinstall: a field-wide operation where unsent work is lost. NICE, 9 Dec 2026. |
| There is a reinstall day anyway (Play Store launch, new phones for everyone) | Move to a proper release key **on that day** | The reinstall is already paid for. |

A developer's debug key works as a team key (it is a normal RSA key; recent SDKs make it valid for about 30 years).
Its weaknesses: the passwords are the public `android`, so the **file is the whole secret**; and it lives in
`~/.android/`, which one cleanup or a new machine silently replaces with a different key. Both are handled by
copying it out once, backing it up, and checking fingerprints.

Android 9+ can also rotate keys without a reinstall (APK Signature Scheme v3 with a signing lineage, `apksigner
rotate`), but every build still needs the old key to sign the older signature blocks, so it does not free you from
the old key. Not worth it for a sideloaded field app.

## Setting it up (Flutter, Kotlin DSL)

`android/app/build.gradle.kts`:

```kotlin
import java.util.Properties

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }
    buildTypes {
        // Debug builds take the team key too, so `flutter run` and a release APK replace each other on a
        // test phone without an uninstall.
        debug { if (hasReleaseSigning) signingConfig = signingConfigs.getByName("release") }
        release {
            signingConfig = if (hasReleaseSigning) signingConfigs.getByName("release") else {
                logger.warn("WARNING: android/key.properties not found: signed with this machine's debug key.")
                signingConfigs.getByName("debug")
            }
        }
    }
}
```

- `android/key.properties` is git-ignored (Flutter's `android/.gitignore` already lists it, `*.jks`, `*.keystore`);
  commit an `android/key.properties.example` with the shape.
- For a debug keystore used as the team key: `keyAlias=androiddebugkey`, both passwords `android`.
- For a new key: `keytool -genkeypair -v -keystore team-release.jks -storetype PKCS12 -alias <app> -keyalg RSA
  -keysize 4096 -validity 10000 -dname "CN=...,O=...,C=UG" -storepass:env KS_PW -keypass:env KS_PW` with a random
  password in the env variable (never on the command line, never printed).
- Keep the keystore and its `key.properties` **outside every repo**, in a folder with a README: what it is, its
  fingerprints, the rules below.

## Where the debug keystore is

| Machine | Path |
| --- | --- |
| Windows | `C:\Users\<user>\.android\debug.keystore` |
| macOS | `~/.android/debug.keystore` (hidden in Finder: Cmd+Shift+G, type `~/.android`) |
| Linux | `~/.android/debug.keystore` |

## Check before anything reaches users

- The keystore: `keytool -list -v -keystore debug.keystore -storepass android` (read SHA-256 and "Valid until").
- An APK: `apksigner verify --print-certs app-release.apk` (in the SDK's `build-tools/<version>/`).
- The key on the users' phones, from an APK they run: the same `apksigner` command. Match the SHA-256 of the file
  you were sent against it **before** building with it.
- Prove it on a phone: install the new build over the users' current APK with `adb install -r`; it must say
  `Success` and keep the session.

## Rules for the key file

- Never in git, never in a chat or group. Share it privately (in person, a Drive folder only the builders open).
- Back it up the day you get it (NICE: encrypted 7z in R2 with a random name, password kept off the PC:
  `cloudflare/r2-publish-app-builds-with-an-agent.md` section 4a). Lost key = every user uninstalls to take a new one; a Play listing made with it
  can never be updated.
- The owner of the original must not delete `~/.android` or move to a new machine without copying the file.
- Firebase: SHA-1/SHA-256 fingerprints matter only for Google sign-in, phone auth, App Check or key-restricted
  Google APIs. Push notifications (FCM) do not need them.

## What happened

- **Letshego (1 Dec 2026)**: two laptops' debug keys; testers uninstalled whenever they switched builds. Nobody used
  the app for real yet, so a proper release key was made and every build moved to it.
- **NICE (9 Dec 2026)**: every rep's APK was signed with the developer's MacBook debug key. I made a new release key
  the Letshego way and proved it on a phone; the user overruled it: the reps use the app every day and a new key would
  make each of them send everything and uninstall. The team key became a private copy of the developer's MacBook
  debug keystore; the proper key was set aside unused for a future reinstall day. Lesson: weigh who would have to
  reinstall before proposing a new key. Proven the same evening: the developer's keystore's SHA-256 matched the reps'
  APK (made May 2026, valid to 2056); a release built on our Windows PC with it installed over his Mac-built APK on a
  phone (`dumpsys package`: firstInstallTime his, lastUpdateTime ours), so a Mac's debug key works from Windows.
