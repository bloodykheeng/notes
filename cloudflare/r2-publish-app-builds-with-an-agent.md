# Publishing app builds to Cloudflare R2 with an AI agent

**For the AI agent.** How we hand out app builds (Android `.apk`, Windows installer, a `release.json`) from a
Cloudflare R2 bucket, and how you upload a new release yourself instead of asking me to drag files into the dashboard.
Written from a real release (Nov 2026). No secrets here: the keys live in a text file on my PC, read file to file.

## 1. How the bucket is laid out

- One bucket for all our apps (`apps`), one folder per app and environment: `<app>/production/`, `<app>/test/`.
- **Fixed file names**, so a release only replaces files and no web page changes: `<app>-android.apk`,
  `<app>-windows-setup.exe`, `release.json` (`{"version", "date", "notes"}`). The web dashboard's download page reads
  `release.json` itself (fetch, so the bucket's CORS allows GET/HEAD from the dashboard's domains) and shows a button
  only for files that exist.
- Public access: the bucket's **Public Development URL** (`https://pub-<id>.r2.dev`) while we test. It is
  rate-limited and has no caching; connect a **custom domain** to the bucket before real traffic.

## 2. The keys (once, by me)

R2 overview page (not the bucket's settings) > **API** > **Manage API tokens** > **Create Account API token**:

- Permissions **Object Read & Write**, **only the one bucket**, never Admin.
- The page shows the Access Key ID, Secret Access Key and the S3 endpoint
  (`https://<account id>.r2.cloudflarestorage.com`) **once**. I save the whole page as a text file in the project's
  `deployment/` folder (outside every repo). You read the values from that file by line number; you never print them,
  never paste them into chat, docs or commits.

## 3. Uploading (you)

No AWS CLI needed: curl 7.75+ signs S3 requests itself (`--aws-sigv4`). Keep the keys off the command line with a
temporary curl config file in your scratchpad, deleted at the end:

```bash
KEYS="<path to the saved token page>"
AK=$(sed -n '<line of Access Key ID>p' "$KEYS" | tr -d '\r\n ')
SK=$(sed -n '<line of Secret Access Key>p' "$KEYS" | tr -d '\r\n ')
EP=$(sed -n '<line of the endpoint>p' "$KEYS" | tr -d '\r\n ')
CFG="$SCRATCH/r2.curl"; umask 077; printf 'user = "%s:%s"\n' "$AK" "$SK" > "$CFG"; trap 'rm -f "$CFG"' EXIT

put() {  # file  key-in-bucket  content-type  [cache-control]
  curl -sS -K "$CFG" --aws-sigv4 "aws:amz:auto:s3" -o /dev/null -w "%{http_code}  $2\n" -X PUT \
    -H "Content-Type: $3" ${4:+-H "Cache-Control: $4"} --upload-file "$1" "$EP/<bucket>/$2"
}
put builds/test/app-android.apk        app/test/app-android.apk        application/vnd.android.package-archive
put builds/test/app-windows-setup.exe  app/test/app-windows-setup.exe  application/vnd.microsoft.portable-executable
put builds/test/release.json           app/test/release.json           application/json no-cache
```

- Region is `auto` (`aws:amz:auto:s3`); the path is `<endpoint>/<bucket>/<key>`.
- **`release.json` with `Cache-Control: no-cache`**, so the download page shows the new version at once.
- Upload the big files first and `release.json` last: the page never announces a version whose files are not there yet.
- 200 on every PUT, then **check from outside**: `curl -sI <public url>/<key>` (200, the same Content-Length as the
  local file) and `curl -s <public url>/app/<env>/release.json`.
- **"Could not resolve host ...r2.cloudflarestorage.com"** while other sites work: the PC's DNS is timing out on the
  storage host (seen 16 Dec 2026). Add `--doh-url https://1.1.1.1/dns-query --retry 3` to the PUT; nothing else changes.
- If curl prints anything that could contain a key, mask it before it reaches the chat (`sed -E 's/[A-Za-z0-9]{32,}/<masked>/g'`).

## 4. Before uploading a build

- Check what server a build talks to: an `.apk` is a zip; `lib/arm64-v8a/libapp.so` holds the Dart strings, so a test
  build must contain the test API host and must not contain anything it should not (an old hard-coded third-party
  address, for example).
- Bump the version in `pubspec.yaml`, write `release.json` (version, date, notes in plain words for the users).
- **A release build that fails on a dev-only plugin** (Letshego, 1 Dec 2026: `GeneratedPluginRegistrant` still listed
  `integration_test` after debug builds and tests) is a stale generated file, not your code: `flutter clean`, then
  `flutter pub get`, then build again. Do it before every release build that follows days of debug work.
- **Say which key signed it.** Without the client's own release keystore the build is signed with the debug key; fine
  for testers, but the day a release key is used, Android refuses the update over it and every phone must uninstall
  first. Tell the testers so, and create the release keystore (kept out of git, backed up) before the first real users.
- **Two developers, two laptops: test one build on a phone before telling testers** (Letshego, 1 Dec 2026). Each
  laptop's debug key signs differently, so a tester switching between the two builds must uninstall (losing unsent
  work): one shared release keystore for the team, in `android/key.properties` (git-ignored), and a build number that
  only goes up. **App Check debug tokens are per build**: a token in `env/test.json` that nobody registered under
  Firebase > App Check > Manage debug tokens makes the whole build fail sign-in ("This copy of the app cannot sign in"),
  while the other developer's build works; the phone's logcat says it (`Debug token ... was rejected by server`). Use
  one team token, registered once. **Google sign-in's `serverClientId` must be the API's own client id** (the one it
  checks the ID token's `aud` against), not Firebase's `default_web_client_id`; otherwise Google's picker and consent
  pass and the API still answers "Google could not confirm this sign-in". Read a build without installing it:
  `aapt2 dump badging` (package, version), `apksigner verify --print-certs` (which key), the Dart strings in
  `lib/arm64-v8a/libapp.so` (host, a baked-in token) and `aapt2 dump resources` (Firebase ids).
- **A push test from a script** needs the API's bot gate passed like the app does: exchange the registered debug
  token for an App Check token (`POST firebaseappcheck.googleapis.com/v1/projects/<id>/apps/<appId>:exchangeDebugToken`)
  and send it as the app would; then give the phone's user something (a target) with the app in the background, with
  its process killed (`am kill`, which a swipe from Recents also does), and open; check `dumpsys notification` for the
  title and body. Stop or clean what the test made.
- **Check the download from outside after uploading**: the public URL answers 200 and its `Content-Length` equals the
  local file's size, and `release.json` is served.
- Windows: an unsigned installer shows SmartScreen ("Windows protected your PC"). Only a code-signing certificate in
  the company's name removes the "Unknown publisher" (an OV certificate, paid yearly; Microsoft's cheap cloud signing is
  limited to a few countries). Until then the download page says "More info, then Run anyway".

## 4. Before choosing a name: find what already links to the bucket

NICE, 9 Dec 2026: I uploaded new APKs under `nice/production/` and `nice/test/` (MRDRS's layout) without looking.
The web dashboard's User Manual already had download buttons pointing at `nice-apks/nhop-prod.apk` and
`nice-apks/nhop-dev.apk` (through `NEXT_PUBLIC_..._APP_LINK` env values, so a search of the code for `r2.dev` finds
nothing). Before the first upload for an app: **list the bucket** (`GET <endpoint>/<bucket>?list-type=2`, signed like
a PUT; split the XML on `<Contents>`), search the web app for env names like `APP_LINK` / `DOWNLOAD`, and ask which
links are printed in manuals or sent to people. Then replace those files in place; never start a second set.

## 4a. Backing up a secret (a signing key) in the same public bucket

NICE, 9 Dec 2026: the user asked to back the reps' app signing key up "in R2 like MRDRS". The only token we have
writes to `apps`, which is public (r2.dev). A signing key there in clear would let anyone sign an update the phones
accept. So:

- **Encrypt first**: `7z a -t7z -mhe=on -mx=9 -p<random 32 chars> backup.7z <folder>\*` (AES-256, `-mhe` hides the
  file names too). Test it (`7z t -p...`).
- **Unguessable object name**: `<app>/backups/<what>-<date>-<24 random chars>.7z`. R2's public URL serves an object
  only by its exact name; the bucket itself answers 404 to a listing from outside (check: `curl <public url>/`).
- **The password never goes to R2** and never into chat or git: a local file beside the uploads for the user, who
  must copy it into a password manager off the PC (else the backup dies with the PC).
- **Restore-test from outside**: download the public URL, `7z x` with the password, check the content (for a
  keystore, `keytool -list -v` and its SHA-256); a wrong password must fail.
- A private bucket would be better; it needs a token with rights on that bucket (only the user can make one).

## 5. Don't

- Don't give the token Admin rights or access to every bucket.
- Don't put the endpoint plus keys in the repo, the app, or a `.env` that ships. The app only ever sees public URLs.
- Don't delete a folder to "clean up" before uploading: replace the files in place (the links never change).
