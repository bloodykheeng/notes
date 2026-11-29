# Push notifications that show in the phone's bar and open the record (Flutter + Laravel + FCM)

How a notice from the server reaches the phone's notification bar and, when tapped, opens the app **on the record it
is about**, whatever state the app was in. Built and tested on Letshego's field app (Android, Galaxy S10, 29 Nov
2026); the server side is Letshego's `App\Notifications\LetshegoNotification` and its push channel.

## 1. The shape

- **The server sends a data-only FCM message** (no `notification` block): `id`, `kind`, `title`, `body`, `link`,
  strings only. Data-only, because the app wants to decide how it looks and what a tap does; with a `notification`
  block Android draws it itself and a tap only opens the app's first screen.
- **The app draws it** with `flutter_local_notifications`, from two places:
  - in front: `FirebaseMessaging.onMessage.listen(...)`;
  - in the background or with no process: `FirebaseMessaging.onBackgroundMessage(handler)`, a **top-level** function
    with `@pragma('vm:entry-point')`, registered in `main()` before `runApp`. FCM starts a background process to run
    it; it shows the notification and ends.
- **The notification's payload is the whole notice** (`jsonEncode` of id, kind, title, body, link), not just a link,
  so a tap can show the notice itself when the record cannot be opened.
- One Android channel (`importance: high`) created at start-up, so notices pop up and sound. Android 13+: ask for
  `POST_NOTIFICATIONS` (`FirebaseMessaging.instance.requestPermission()`).

## 2. A tap opens the record: two paths, both needed

| When the tap comes | How the app hears it |
| --- | --- |
| The app is running (in front or in the background) | `FlutterLocalNotificationsPlugin.initialize(onDidReceiveNotificationResponse: ...)` |
| The tap **started** the app (no process) | `getNotificationAppLaunchDetails()`; act on it **after** the session is restored and the first frame is drawn (a post-frame callback), or there is no signed-in user and no navigator yet |

- Navigate through **one global `GlobalKey<NavigatorState>`** given to `MaterialApp.navigatorKey`, so a tap can open a
  screen whatever is showing.
- **Map the server's link to the app's own screen in one place** (a router), reading the record from the phone's own
  database so it works offline. The server's links are the web dashboard's paths
  (`/dashboard/pipeline/<client id>`, `/dashboard/journey-plans/<id>`, `/dashboard/loan-applications/<id>`); keep
  them, and map path segments to screens in the app. **Fall back to the notice itself** (title, message, archive)
  when the path is not one the app shows or the record is not on the phone. Never a dead tap.
- Open the same screen the lists open for that record, so Back and the screen behave the same.

## 3. Testing it on a real phone (adb)

- **Send a real notice** from the server (Laravel: `php artisan tinker`, `$user->notify(new SomeNotice(...))`), with the
  queue worker running; check the token is registered first (`push_tokens` row for that user).
- **See it arrived** without looking at the screen: `adb shell dumpsys notification --noredact`, look for
  `pkg=<your package>` and `android.title=`.
- **Tap it**: `adb shell cmd statusbar expand-notifications`, `uiautomator dump`, find the node by its title, tap its
  centre. **A first tap may only expand a group** of the app's notices: dump again and tap the notice itself.
- **Test the three states**, because each takes a different path:
  1. in front / in the background (Home key);
  2. **no process**: end it the way Android does after a swipe-away. On a debug build:
     `adb shell "run-as <package> kill -9 <pid>"` (`am kill` often does nothing while the app is cached). The push
     starts a background process to draw it; the tap cold-starts the app;
  3. **force-stopped** (`am force-stop` or Settings › Force stop): Android delivers **no FCM at all** until the person
     opens the app again. That is Android's rule for every app, not a bug: do not use force-stop to test "app closed".
- Check what opened: `dumpsys window` → `mCurrentFocus` must be your activity, then `uiautomator dump` for the title.

## 4. Traps

- `firebase_messaging` 17 deprecates `getToken()` for a "direct send" model (Firebase Installation IDs); a server
  sending with the classic FCM registration token (kreait/firebase-php `CloudMessage::toToken()`) needs `getToken()`.
- A notification drawn from the background isolate cannot touch the app's state; keep everything it needs in the
  payload.
- iOS: needs `GoogleService-Info.plist`, an APNs key uploaded to Firebase, the Push Notifications capability and
  `DarwinInitializationSettings`; `getNotificationAppLaunchDetails` covers the cold start there too.
- Widget tests: give the notification service a fake (no platform channel) with the same methods.

## 5. The checklist

- [ ] Data-only messages from the server; the app draws them in front and from a top-level background handler.
- [ ] Payload = the whole notice; one router maps the link to a screen, falling back to the notice.
- [ ] Tap while running: `onDidReceiveNotificationResponse`. Tap that starts the app: `getNotificationAppLaunchDetails`
      after the session and the first frame.
- [ ] Tested on a phone in front, in the background and with no process; force-stop not used as "closed".
