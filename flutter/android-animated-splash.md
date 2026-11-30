# An animated launch screen that actually shows (Android 12+)

Letshego, 30 Nov 2026. The first try (a Flutter "intro" widget after the native splash) **never showed**: a debug
build takes ~7 s to its first frame, the frame clock jumps after a held first frame (`deferFirstFrame`), so a 950 ms
Flutter animation finished in about 260 ms of real frames. The user called it broken and it was removed.

## What works: animate the native splash itself

Android 12+ draws the launch screen from the theme, and its icon may be an **AnimatedVectorDrawable**. It runs in the
system, before Flutter starts, at full frame rate, whatever the build. Inspiration: github.com/YashMakan/awesome-splash-animations
(Netflix-style reveals: pieces flying in, a pop, a sweep).

1. Draw the mark as vector paths (`res/drawable/splash_animated.xml`, `<animated-vector>` with inline
   `aapt:attr`). Letshego's mark is three shards: three `<group>`s with a `<path>` each, coordinates taken from the
   launcher PNG (viewport 432), all inside a `mark` group with a pivot at the centre.
2. Start state in the vector (shards offset, `fillAlpha="0"`, mark scaled 0.6); `<target>`s animate `translateX/Y`,
   `fillAlpha` and the mark's `scaleX/Y` (`overshoot_interpolator` for the pop). Stagger with `startOffset` (0, 140,
   280 ms). Under one second.
3. `values-v31/styles.xml` and `values-night-v31/styles.xml`:
   `windowSplashScreenBackground` (brand colour), `windowSplashScreenAnimatedIcon` = the AVD,
   `windowSplashScreenAnimationDuration` = 1000.
4. Keep the visible mark inside the icon's circle (288 dp icon, 192 dp circle): scale the group, do not crop the PNG.
5. Android 11 and older keep the static `launch_background.xml`.

## How to check it (screenshots are too slow)

`adb shell settings put global animator_duration_scale 10`, cold-start the app, take a few screencaps 0.6 s apart,
then **put it back to 1**. Ten times slower, each piece can be seen arriving.
