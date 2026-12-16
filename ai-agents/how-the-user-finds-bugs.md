# How I find the bugs you miss, and how to test like me

**For the AI agent.** Over the Letshego round (26 Nov to 16 Dec 2026, about 300 tracked requests) almost every bug
that reached a release was found by me with a phone in my hand, not by the agent's tests. The agent's tests passed,
its logs said "read in 12 ms", and the screen was still wrong. This note says what I look at, with the real cases,
so you look at the same things **before** you hand me a build. Read it with
[who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md) (how I talk) and
[look-at-your-own-screens.md](look-at-your-own-screens.md) (taking pictures of your own work).

---

## 1. What I look at

### 1.1 The first frames, not the final state

I open a page and watch what it does in the first half second. Anything that changes after the page appears is a
bug to me, even if it ends right.

| What I said | What it was |
| --- | --- |
| "I first see 0, then they show up" | A header count drawn as 0 before the phone had read it (`int _count = 0`) |
| "first empty, then after some ms the target shows up" | A list pushed empty that read its rows in `initState` |
| "the circles colour in after some seconds" | A record drawn before its data, then patched in pieces |
| "the values shake or change" | One fact drawn from two sources (a provider copy and the database) |
| "every time I switch to History I first see a loading skeleton" | The tab asked the server on each switch instead of drawing the kept copy |
| "it shows one history, then flickers to another" | A History built on the phone drawn first, then replaced by the server's |
| "the three dots appear late" | A menu built only after an async read finished |

**What to do:** a page opens complete or not at all. The opener reads what the page shows (rows and counts) and
pushes the page with it; a number not read yet is drawn as nothing, never 0; a skeleton only after 200 ms. Prove it
with frames, not a log: `adb shell screenrecord`, then tile the frames with ffmpeg at 8 per second
([../flutter/offline-first-data-flow-drift.md](../flutter/offline-first-data-flow-drift.md), "Prove instant with
frames"). A log line said 7 ms the day the keyboard was sliding over the page.

### 1.2 The same screen as another role, or in another place

I fix one place, then I open the same kind of screen somewhere else. "As a relationship officer the History is
instant now, but as a sales agent it shows loading first": the fix went into the officer's record only. "Lists
under Leads show the stage, the Prospects list doesn't". "This issue could be in many other forms."

**What to do:** when you fix a pattern, list every screen with that pattern (grep the widget, the key, the hard-coded
word) and fix them all in the same change. Then open each one, as each role that has it.

### 1.3 Consistency between screens and between web and app

"Why don't we be consistent and use only the pencil, like in the client view, with options Prospect or Lead?" The
officer's record had one pencil with a menu, the sales agent's had a pencil and a three-dot menu. The web said
"Prospect details", the app said "Name, phone, email".

**What to do:** a new screen starts from the existing one that does the same job. When the web changes a word, the
app changes it too, in the same round.

### 1.4 Labels against what I just did

I make Mary a lead, then open Edit lead details: "it says Mary is Prospect". I capture two prospects offline and Me
says "December: Captured 0". I know what I did, so a label that disagrees jumps out.

**What to do:** after every action in a test, read every label on the next screen and ask whether it matches what was
just done. Never hard-code a fact that comes from data (the chip said `'Prospect'` in the code). One function decides
a fact everywhere (`stageOf`), one widget draws it (`StageChip`).

### 1.5 The real world, not the happy path

"People change locations. If I can't edit it, they can never be visited again, or I must record them as new people."
"A plan's leads say Not finished: show their status, like Loan rejected." "8 of 60: there is no way to click and
see the 8." I think as the field officer and the branch manager who will use it on a bad day.

**What to do:** for each rule you build, ask what happens next week (they moved, they were rejected, the target is
half done) and whether the person can act on what the screen shows. A figure must open its rows.

### 1.6 Offline, then online again

I turn data off, work, turn it on, and watch what changes. Found that way: a notice read offline came back unread at
the next refresh; History offline was empty; Me's figures ignored offline captures; "No routes assigned" offline.

**What to do:** every optimistic local change needs an unsent mark, or the next refresh undoes it. Test as I do:
change offline, come back with the server failing, then working.

### 1.7 Speed I can feel

"Login is taking so long to bring the code, is it my network?" It was the email sent inside the request. I
remembered CFP OAG had the same and was fixed by queueing. "The client's details take seconds" was the keyboard.

**What to do:** measure before guessing (time the request, record the screen), and check coding-notes for the same
symptom in another project before inventing a fix.

### 1.8 I watch your automation too

While the agent ran integration tests on my phone, I was looking at it: "the app went to lead and closed itself",
"it asked me to allow location", "I see no app on my phone, is it still building?", "it stopped on the client
overview: intended, or a crash?". Twice the agent did not know its own test had failed until I said so.

**What to do:** read a test's output as it runs, not at the end of a batch. Know what the phone should be showing at
each step, and check it (a screenshot over adb). If the person can see your test better than you can, you are not
testing. How we run phone tests now: [../flutter/integration-tests-on-a-phone.md](../flutter/integration-tests-on-a-phone.md).

### 1.9 I remember other projects

"Same architecture as MRDRS: the download happens before Home." "We had the same issue in CFP OAG." "Why build our
own change events on sqflite when Drift is already in the app, and MRDRS used it?" That last question moved the whole
app to Drift (16 Dec 2026), which fixed the flicker class of bugs at the root.

**What to do:** read the project-specific lessons in coding-notes before designing (MRDRS, NICE, CFP). When a
symptom keeps coming back after local fixes, question the architecture, not the screen.

### 1.10 Security and data, by instinct

"People set an app PIN: I hope the code change doesn't affect it." "A lending app should email when the account signs
in from a new device." "Nothing unsent should ever be wiped." These came from me, not from a spec.

**What to do:** for every change near sign-in, keys, storage or sign-out, say what it does to the PIN, the token, the
encrypted file and unsent work, before I ask.

### 1.11 Small things in the tools

I notice the editor and the machine too (VS Code saying "metered connection" in its status bar, a permission dialog,
a sheet that is not dated by month). Answer those plainly; they are part of the work.

## 2. How I ask, and the answer I want

- **"Is that correct behaviour, or the same issue as earlier?"** wants a verdict with the reason: "a bug, the same
  cause as row 273, fixed in 1.1.0 (17)" or "correct: Update KYC shows only during an open visit". Not five options.
- **"Hope it's not in other places"** means fix every instance (§1.2).
- **A screenshot and one line** means: look at the whole picture (URL, numbers, every control), not only what I
  circled.
- **"Be serious", "use professional ways"** means I watched you guess, rerun or wait. Stop and measure.

## 3. How I use ChatGPT, and what you do with it

I sometimes paste an analysis from ChatGPT (or Gemini): a review of the Drift move, "verify the flow by readiness
conditions, no arbitrary delays", "Tickers keep `pumpAndSettle` from finishing: find the ticker's owner". I use it
as a second reviewer, the way a developer asks a colleague.

What to do with it:

1. **Read it in full** and treat it as a review, not an order and not an attack on your work.
2. **Check each claim against this code and our docs.** Several were exactly right (the endless animation keeping
   `pumpAndSettle` waiting led to the real bug: the lists' foot spinner that never stopped). Some did not fit our
   setup (advice for a different database, a package we do not use).
3. **Say plainly which parts you take and which you don't, and why**, then do it. Credit it in `decisions.md` when it
   decided something ("the user with ChatGPT's review", 16 Dec 2026).
4. Never follow it blindly, and never dismiss it because it came from another model.

## 4. Before you tell me it is done (the checklist)

1. Built and installed **the build I will use** (the test server's, signed with the team key), not only a debug run.
2. Each role that has the screen: opened it, and the screens that lead to it and from it.
3. **First frames recorded** for anything that loads (open, back, tab switch, search, pull to refresh): no 0, no
   empty list, no skeleton under 200 ms, no flicker, no keyboard over the page.
4. Every label on the screen matches the data you just made (stage, counts, dates, who).
5. The same pattern searched for across the app and fixed everywhere; the list of places in your report.
6. Offline, then online: nothing lost, nothing undone, nothing doubled.
7. Tests: the unit and widget tests for what changed, the phone walk-through for the role, **read as they run**.
8. The tracker row, the shared sheet, the docs and the decisions written in the same change.
9. A report in my terms: what I will see, what you tested and how, what is not done, and the one question I need to
   answer.

If a step cannot be done (no phone connected, no network), say so in the report; do not skip it quietly.
