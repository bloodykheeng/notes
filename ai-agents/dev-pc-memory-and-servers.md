# Working on my development PC: 16 GB of memory, several apps, one at a time

**For the AI agent.** My PC is Windows 11 with **16 GB of RAM**. A project often has three apps (a Laravel API, a
Next.js website, a phone app) and each comes with servers. If they all run at once, alongside VS Code, Chrome and a
check or an install, the PC runs out of memory and **VS Code freezes**: I have to restart it and the session is
lost. Read this before you start a server, a build, a test suite or an install.

## What happened

| When | What | Cause |
| --- | --- | --- |
| MRDRS, Nov 2026 | One huge SQL file imported at once froze the PC | Too big a job in one go; it had to be split into parts |
| Kheengz, 14 Dec 2026 (morning) | The Next.js dev server crashed on every page (Turbopack `0xc0000142`) | 2 GB free: VS Code 3.8 GB, Chrome 2 GB, every server running |
| Kheengz, 14 Dec 2026 (afternoon) | VS Code froze, memory at 81%; restarted | Several heavy jobs at once (a build, tests and writes in parallel) |
| Kheengz, 14 Dec 2026 (evening) | VS Code froze again (CPU 97%, memory 87%): "Claude Code stopped responding" | The website's dev server, the API, Reverb, the queue and Expo all running while working only on the phone app, and the first `npx expo lint` spent 7 minutes installing ESLint |
| Kheengz, 15 Dec 2026 | Free memory fell to 0.6 GB, "System UI isn't responding", adb hung, later Windows pushed the emulator to disk | The Android emulator started with its defaults (2 GB inside, a 1280x2856 screen drawn in software): 3.4 GB on its own. Started lean it took 2.9 GB ([../reactnative-expo/android-emulator-without-android-studio.md](../reactnative-expo/android-emulator-without-android-studio.md)) |

## Roughly what each thing takes

| Thing | Memory | Notes |
| --- | --- | --- |
| VS Code with Claude Code | 2.5 to 4 GB | Grows over a long session |
| Chrome | 0.4 to 2 GB | Many tabs, or the browser tools |
| `next dev` (Turbopack) | 1 to 2 GB, more as pages compile | The biggest server; the first to stop |
| `next build` / `next start` + Playwright | 2 to 3 GB while building | Never alongside another heavy job |
| Expo (Metro) | 0.2 to 0.6 GB | Bundling for the phone spikes the CPU; grows over a session |
| Android emulator (`qemu-system-x86_64-headless`) | 2.9 GB lean, 3.4 GB with its defaults | The heaviest thing after VS Code: start it lean, stop it when done |
| `php artisan serve`, `queue:work`, `reverb:start` | about 50 MB each | Cheap, but stop what the task does not use |
| MySQL (Laragon) | 0.3 to 1 GB | Leave it running |
| `tsc`, ESLint, PHPStan, the Pest suite | 0.5 to 1.5 GB each | One at a time |
| `npm install` / `composer install` / a tool's first run that installs something | CPU, disk and memory for minutes | Counts as heavy (Expo lint's first run is an install) |

## The rules

1. **Work on one app at a time, and run only its servers.** Before you start, say which you need for the task, and
   stop the ones you started that it does not use:

   | Task | Run | Leave off |
   | --- | --- | --- |
   | The phone app | API (`--host=0.0.0.0`), queue worker, Expo | The website's dev server; Reverb unless the app uses it yet |
   | The phone app on the emulator (no phone plugged in) | The emulator lean, API, queue, Expo with `--localhost`; about 4 GB free first | The website's dev server; Chrome if I agree to close it |
   | The website | API, queue, Reverb (if live screens), `next dev` | Expo |
   | API only (tests, migrations) | Nothing, or the API alone | Everything else |
   | A browser test run | The production build the script starts | `next dev` (it shares port 3000 and memory) |

2. **Check free memory before anything heavy**, and say it:
   `(Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024` (MB, PowerShell). To see what is using it:
   `Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 Name, Id, @{n='GB';e={[math]::Round($_.WorkingSet64/1GB,2)}}`.
   A large "Memory Compression" means Windows is already squeezing.
   Under **3 GB free**: stop servers you started that the task does not use before starting a build, a suite or an
   install. Under **2 GB**: do not start it; tell me what is using the memory (VS Code and Chrome are mine to close).
3. **Heavy jobs one after another, never together**: a build, a test suite, `tsc`, a linter, an install. Wait for
   one to finish before the next. A job in the background still counts.
4. **Big data in parts** (MRDRS): an import, a seed, a backfill split into chunks with a pause between them.
5. **Stop only what you started**, by its process id, and stop the whole tree: `php artisan serve` leaves a
   `php -S` child holding port 8000, and `npx next dev` runs under `cmd` and `npx` (`taskkill /PID <id> /T /F`, then
   check the port is free).
6. **After the work, or when I say I am leaving: stop every server you started** and say what is still running.
7. **Restart Expo after adding a package or changing `.env`**; restart the queue and Reverb after changing PHP
   they run. Stop the old one first, so two never run at once.

## Signs it is happening

- Task Manager over 85% memory or CPU near 100% for long.
- VS Code: "Claude Code stopped responding in this tab"; slow typing.
- Next.js: Turbopack errors such as `0xc0000142` (a helper process could not start), pages that never compile.
- Requests timing out on the first call after a start.
- The emulator: "System UI isn't responding", adb commands that never return, its memory in Task Manager dropping
  below 1 GB (pushed to disk).

Then: stop the heaviest server you started (usually `next dev`), wait, check free memory, and carry on with one job.

## In each project

Put the project's own version in its `CLAUDE.md` (which servers each task needs, the ports, how to stop them) and
its README's "Running" section. Kheengz: `kheengz-workspace/CLAUDE.md` "Servers on this PC" and `docs/lessons.md`.
