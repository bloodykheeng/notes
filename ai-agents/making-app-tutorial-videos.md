# Making app tutorial videos with an AI agent (screen, captions, music, editable kit)

**For:** an AI agent (or a developer) asked to make short training videos of a desktop app, the kind made by hand in
Camtasia: real screens, a moving mouse, a caption per step, soft music, an intro and an outro. **Worked example:**
MRDRS (a Flutter Windows app), 17 Dec 2026: "Register a patient and start a visit", 2 min 25 s. The method needs no
paid tools: ffmpeg, PowerShell, Python with Pillow.

## 1. What the owner wants (and why each part matters)

- **Short and on point**, few videos, in the order people need them (MRDRS: 1 Getting started, 2 Setting up the
  facility, 3 A patient's day start to end, 4 Reports), with short per-step clips cut from the long one.
- **Editable afterwards** (a Camtasia kit, like design mockups the owner can open in XD): **the app changes, and an
  edited step must not mean recording the whole video again.** So build every video from **one segment per step**,
  keep the raw segments, a caption file per segment, the title cards as layers, the music, and the scripts.
- **Looks like a person:** a smooth mouse, natural typing, a little faster than life (the owner found the first cut
  "a bit slow").
- **Captions never cover what is shown** (the first cut hid the district picker under a caption).
- **Popular, calm piano** under it, royalty-free, credited.
- **Clean demo data**, never real patients or customers.

## 2. The tools (all free)

| Job | Tool |
| --- | --- |
| Drive the app | PowerShell + user32 (`SetCursorPos`, `mouse_event`, `keybd_event`), `SendKeys` for text |
| Record the screen | ffmpeg `ddagrab` (Desktop Duplication, about 30 fps) encoded on the GPU (`h264_qsv` on Intel). `gdigrab` gave only 15 fps |
| Captions, cards, joins, music | ffmpeg `drawtext`, `xfade`, `zoompan`, `afade`; Pillow renders the title cards |
| Music | Kevin MacLeod, incompetech.com (CC BY 4.0, direct MP3 links; credit in the outro). Calm piano: "Gymnopedie No 1", "Touching Moments Two - Higher", "Healing" |

## 3. The method

1. **Make a clean demo place.** A separate demo account or site with tidy, clearly fake people (MRDRS: a demo
   facility on the TEST server, made through the console API with the login read file to file). Never film a list
   full of "asdasd" test rows, never real data. Blur the "test server" badge in the edit.
2. **Learn each screen before recording, unrecorded.** Open every form and every dropdown once, screenshot it, note
   the coordinates. Watch for forms that **change shape as you type** (MRDRS: the age picks the age group and the
   fields move; the sex fills the ID prefix; for a woman the visit-type menu has more items and opens higher). Plan
   values that do not trigger a re-layout mid-typing (an age of 52, not 28: the first digit "2" flipped the form).
3. **Write a take script per step** (segment): set the screen up unrecorded, start the recorder, then actions with a
   caption mark before each (`Cap 'Click New patient'`), then stop. Pause ~0.5 s after clicking a field before typing
   (Flutter text fields drop the first keys otherwise). `SendKeys` Ctrl combinations and pasting did not reach the
   Flutter fields: type, and use Backspace to correct.
4. **Record** with ddagrab + GPU; stop ffmpeg with `q` on its stdin (a killed recorder leaves a broken file).
5. **Check the take** from screenshots taken during it (checkpoints), before editing. Redo a segment rather than
   patching a wrong value into the edit.
6. **Build** with one script: intro card (logos, title sliding up, slow zoom) → segments → outro card ("That's it!",
   the next video, where to ask, the music credit); short crossfades; music at ~30% volume with fades; **the app
   scaled to 90% with a caption strip beneath it**, so a caption can never cover the screen.
7. **Export the kit** beside the MP4: segment MP4s, one `.srt` per segment (Camtasia: Import Captions), card layers
   as transparent PNGs, the music, a README.
8. **Share:** upload the MP4s to the project's public file storage for a permanent link; the kit stays local.

## 4. Lessons (each one cost a take)

- **Never drive the mouse while the owner is using the computer.** Clicks land in their editor (MRDRS: in VS Code;
  nothing changed, by luck). Ask for the computer, say how long, and stop at once if they are typing. Bringing the
  app forward (restore, maximise) flickers: warn that windows will jump.
- Captions over the picture hide what you are showing: put them in their own strip.
- Real-time recording plus caption reading felt slow: about 30 to 40% faster mouse and typing, shorter pauses.
- A form that rebuilds while you type loses keystrokes: type values that keep the layout still, or type the whole
  value only after the layout has settled.
- Dropdown menus position themselves around the selected item and grow with the options: screenshot each menu in
  the exact state you will record it in.
- A record cannot always be deleted afterwards (MRDRS keeps patients with visits): a failed take leaves its record;
  plan names so leftovers look natural in the demo list.
- One long take means one mistake redoes everything, and one app change redoes everything: segments.
- **A date field can open two pickers in a row** (a date, then a time): a take that presses only the first OK leaves
  the field empty and the form will not save. Walk the whole field through once, unrecorded, before scripting it.
- **Filters move buttons:** the same list with a filter on has fewer columns, so the row's open button sits elsewhere.
  Screenshot the list in the filtered state you will record.
- **Pull a few frames from every take** (`ffmpeg -ss <t> -frames:v 1`) at the moments that matter (a value picked, a
  Save) before moving on: a screenshot at the end does not show that a dropdown pick in the middle missed.
- **Steps that change data cannot be re-taken on the same record** (dispensed, paid): the next take needs a fresh
  record. Explore those screens with Cancel, then record once.
- **Explore without side effects:** buttons that send data out (an upload to a government system) are found in the
  code first and never pressed; generate or preview only, and say in a caption who presses the real button.
- **No apostrophes or commas in file names the builder puts inside an ffmpeg filter** (`patient's` broke the build):
  keep the wording on the title card, not in the file name.
- Check the app's online badge before a take: a brief "Offline" chip in the corner looks like a fault on video.
- Each video its own calm track (same composer, different mood) helps people tell them apart.
- **Captions ran ~2 s ahead of the actions** (the owner noticed after the links were sent): the recorder starts the
  screen capture, waits for it to settle, gives the app the keyboard, and only then starts the caption clock, so the
  video leads the marks by 2.2 to 2.8 s. The builder now measures each segment's lead (video length minus the
  clock's "end" mark) and cuts it from the start; the kit's raw clips keep it, so their `.srt` times move by the same
  amount. Check sync on the first build at a click you can see (a dropdown opening), not only that captions exist.
- **After any change to how segments are cut, compare the picture's length with the music's** (`ffprobe` each
  stream): when one trimmed part came out a fraction shorter than planned, the crossfade chain stopped there and the
  video froze after 3 minutes while the music played on. Pad each part with its last frame and cut it to its exact
  planned length (`tpad=stop_mode=clone`, then `trim=duration=`).

## 5. Files (MRDRS)

`D:\coding\new wave\mrdrs\training videos\`: `work\rec.ps1` (driver + recorder), `work\segs\` (take scripts, segment
recordings, marks), `work\build2.py` (builder + kit), `assets\` (logos), `music\`, `final\` (videos and kits). Project
note: `mrdrs-workspace/docs/training-videos.md`.
