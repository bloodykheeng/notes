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

## NICE, 9 Dec 2026: a whole logo, and an animation that never stands still

NICE's logo is a picture with text ("NICE House of Plastics" under a house with four coloured window panes), not a
mark of three shapes. What failed, in order, each rejected by the user on the phone:

| Tried | What the user saw |
| --- | --- |
| A vector of the house only (no text) | "It doesn't write NICE House of Plastics": the logo must be whole |
| The PNG as the splash icon (`windowSplashScreenAnimatedIcon` = a bitmap) | "The first splash is a static logo" |
| A `<layer-list>` sizing the PNG with `android:width/height` | The system ignored the item size: logo stretched. Use a square PNG with the logo padded inside it |
| 16 PNG frames in an `<animation-list>` (0.9 s) | Played, then **sat on the last frame for the 4 to 8 s a debug start takes**: "still a static image, so boring". Each frame is also a full bitmap in memory (864 x 864 = 3 MB) |

What works:

1. **Trace the logo into vector paths** with a script: marching squares at the half-alpha line on a 2x upsampled
   mask, then Douglas-Peucker, `fillType="evenOdd"` so letter holes stay holes. About 1,700 points for the whole
   logo; drawn back into a PNG beside the original to check it by eye. The script lives in the app
   (`tool/splash_vector.py` in NICE's app), so the next logo change is one command.
2. **Split what moves.** The four panes were cut from the logo by flood fill from a seed in each one; each is its own
   `<group>` with its pivot at its centre.
3. **Intro, then a loop that lasts as long as the start does.** The logo fades in, grows from 85% and rises (300 ms);
   the panes pop in clockwise (`overshoot`, 120 ms apart); then each pane bounces in its own quarter of a 1.6 s
   round, with `repeatCount="infinite"` and `<keyframe>`s in a `propertyValuesHolder`. Use nested groups when two
   animations move one thing (an outer group pops, an inner group bounces), never two animators on one property.
4. **Flutter carries the same bounce on** with the same logo at the same size and place (168 x 81 dp), and the
   product name fades in under it, so the hand-over is not a jump. `deferFirstFrame` 0.7 s, so a fast release start
   does not cut the pop-in off.
5. The launch screen is always white: the app's own dark setting is not known yet. Flutter's splash follows the
   app's theme and fades to it.

Checking it without a video decoder on the PC: a shell script on the phone that force-stops the app, starts it with
`monkey -p <package> -c android.intent.category.LAUNCHER 1 &`, then runs `screencap` in a loop printing the time of
each; pull the PNGs and paste them into one sheet. Each shot showed a different pane up, so the native splash was
seen moving, then the Flutter one taking over.

## How to check it (screenshots are too slow)

`adb shell settings put global animator_duration_scale 10`, cold-start the app, take a few screencaps 0.6 s apart,
then **put it back to 1**. Ten times slower, each piece can be seen arriving.
