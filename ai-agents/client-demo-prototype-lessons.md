# A demo prototype for a new client: what I had to teach the agent (FieldSense AI, Alpha edition, Dec 2026)

Read this before you build a clickable demo for a client in a business you have not modelled before. On 18 Dec 2026
an agent built an edition of the FieldSense AI prototype for an investment fund manager (Alpha Asset Managers). The
first pass was a generic CRM with approvals, small type, one cramped form and a sign-in copied from another client. I
called it "ugly, makes no sense". It took five rounds of my screenshots to get a demo worth presenting. Every lesson
below is one of those rounds: learn them here, not from me.

Pair it with [navigation-and-client-pipeline.md](navigation-and-client-pipeline.md) (lists, record pages, the
pipeline), [how-the-user-finds-bugs.md](how-the-user-finds-bugs.md) (how I test) and
[look-at-your-own-screens.md](look-at-your-own-screens.md) (render and read every screen). The prototype itself:
`D:\coding\new wave\fieldsense ai\fieldsense-ai` (`_src/invest.py`, its `docs/decisions.md` and
`docs/lessons-alpha-edition.md`).

## 1. What went wrong, round by round

| Round | What the agent built | What I said | What fixed it |
| --- | --- | --- | --- |
| 1 | Generic sales CRM: approvals, "Record application" form with squeezed words, no way to add a client, a sign-in that looked like the previous client's | "No add client", "words are squeezed", "your flow is ugly, makes no sense", "the login is so Letshego" | Model the client's real work first (section 2): Prospect, Lead, Investor; no approvals, their own system decides |
| 2 | The right flow, but small type, a busy map, buttons that went nowhere, five roles, an "Advisors" page with "Add advisor", "Clients" twice in the sidebar, County missing, light and dark looking the same | "Words not clear, things are small", "the map is not professional", "Add place isn't working", "only two roles, be serious", "advisor is a role", "why do you skip county", "how do they add another account" | Sections 3 to 6: two roles, a report instead of the page, all six place levels, every button opens a screen, larger type, a calm map, light first |
| 3 | Two sign-in pages (one per edition), demo role cards on the app sign-in | "How do I go back to choose NGO", "having two is confusing", "roles on the login make no sense" | Section 5: one sign-in per platform with the industry chips; a demo-only role choice on its own screen, only where an industry has two roles |
| 4 | Distribution's and NGO's menus opened Lending's planning and admin pages (Lending's menu, loan roles); nothing said which industry you were in; Sign in always led into Lending | "How do I know I'm in Distribution or Lending", "I came in as Distribution and saw Lending's roles", "serious inconsistencies, maybe in other sectors too" | Section 5b: every industry stands on its own, a badge everywhere, the sign-in follows the chip, and an automatic check |
| 5 | Saves that opened the previous screen anew, a calculator with Save and "Share with the client", the pipeline newest first | "You get lost in screens", "what is Save in a calculator", "why still so inconsistent", "prospects first, then leads, then investors" | Section 4: Back returns where you came from (and a build check), a tool has no Save, lists follow the flow |

## 2. Model the business before drawing anything

- **Ask where the money and the approval live.** A fund manager's accounts are opened and approved in *their* system.
  Our product follows the field work around it: it records the numbers their system gives (the application number,
  then the account number). Drawing an approval engine because the last client (a lender) had one was the first
  mistake.
- **Stages are what changes in the client's world**, each with the record that proves it:
  - **Prospect**: met in the field. Name, phone, the GPS point and a few details.
  - **Lead**: an account was opened on their system and the first deposit paid. The application number is recorded.
  - **Investor**: they opened the account. The account number is recorded.
- **Name every repeat activity and count it.** An investor opening another fund is still work for the advisor.
  The agent had no word for it. It is now an **additional account**: recorded like the first, shown with its own
  chip, its own figure on the overview, its own line in the audit trail and its own column in the reports.
- **Use the words the sales team uses.** "Client pipeline", not "Clients" or "Records". Presenters read these words
  out loud.
- **Appointments are part of the flow.** "Come back on Thursday" is how field sales works. Appointments go to the
  advisor's phone calendar, and the app shows a calendar of who to meet.

## 3. Roles, people and places

- **As few roles as the business has.** Here, two: **Admin** (the dashboard; sees everything, and can do all an
  advisor does) and **Financial Advisor** (the app; their own clients). Inventing Team Leader, Operations and Head of
  Sales made it look unserious.
- **People with a role are users.** You add an advisor in Users, by giving them the role. Their figures are a
  **report** (Reports › Advisor performance). There is never an "Advisors" page with an "Add advisor" button.
- **The client's real place levels, all of them.** Uganda is Region › District › County › Sub-county › Parish ›
  Village. Skipping County in forms and filters was noticed at once. If places are optional (for reports and the map
  only), say so on the form.
- **The dashboard runs the whole process too.** An Admin adds a client, edits one, makes a lead (with the application
  number), records the account number and opens another account, all from the web. It is not only a monitor.
- **What belongs to a record lives on that record.** Accounts belong to the client: a section of the client's page with
  "Open another account", never a menu item of their own. A separate Accounts page made the demo look like an account
  management system, which the client's own system already is.
- **A client's location is visible**: a map on the record page (web) and a small map on the phone, plus the
  coordinates linking to Google Maps.

## 4. Every control works, and the navigation never lies

- **Every button, tab, card arrow and menu item opens a screen.** "Add place isn't working" and "Add user not working"
  are the bugs a client finds first. Each one becomes a dialog over its page, or a page of its own.
- **A dialog dims its page and removes the page's hotspots**, so only the dialog answers. (In the generator:
  `s.links = []` before drawing it.)
- **Run a link checker before every push**: every target exists, and every screen can be reached from another one.
  The snippet is in section 8.
- **Back returns where you came from.** Every back arrow follows the history; Save, Cancel and close go *back*, never
  forward to a fresh copy of the screen you came from (that made Back land on the form again: "you get lost in
  screens"). A wizard's Done goes *up* to the record it started from and drops the steps. Check it in the build: no
  two app screens may open each other anew (the check found 15 such pairs the first time it ran).
- **A tool has no Save.** A calculator updates as you type; what leaves it is a PDF through the phone's share sheet,
  not "Share with the client" pointing at a client page.
- **Lists follow the flow**: prospects, then leads, then investors, not newest first.
- **No item repeats its group's name in the menu.** The group "CLIENTS" with the item "Clients" read as a mistake. Use
  MONITOR (Overview, Field map, Reports), SALES (Client pipeline, Accounts), ADMIN (Users, Roles & permissions,
  Locations, Audit trail).
- **Filters that a presenter can demo:** by stage and by place, from the top down, plus advisor, product and period.
  Add a filters drawer and an Export dialog. Reports are what a sales head shows their boss.

## 5. One way in, one way out

- **One sign-in per platform for the whole demo**, carrying the industry chips (none chosen in advance). Every
  industry signs out back to it. A second, client-branded sign-in inside the same prototype left me with no way back
  to the other industries.
- **A client-only link** (here `alpha.html`) may keep its own branded sign-in, because it shows only that client. The
  build leaves that sign-in out of the shared prototype and points its links at the shared one.
- **Demo-only choices never sit on the sign-in.** In real use the account decides the role. Lending has two app roles,
  so tapping Lending opens a "Sign in as" screen. Industries with one role go straight in.

## 5b. Several industries in one demo: each stands on its own

- **No industry borrows another's pages.** "Shared" admin pages drawn for one industry carry that industry's menu
  and roles, so one click moves the viewer into it. Draw each industry's own Users, Roles, Locations, Plans,
  Field map and Reports, from its own data.
- **Always show where the viewer is**: an industry badge in the dashboard sidebar and on the app's Me. Changing it is
  signing out, to that industry's sign-in, where the chips are.
- **The sign-in follows the chip**: "Sign in to Distribution" goes into Distribution. On the app every industry passes
  the same code step; only an industry with two app roles asks which one, after the code.
- **Same pattern everywhere**: if one industry has a badge, a sign-out target or an Add user dialog, all have it. I
  test by entering each industry and clicking the same things.
- **Check it automatically.** The build counts links whose target belongs to another industry (only the sign-in
  chips may cross) and prints "no link leaves its industry". A crossing is a bug, not a detail.

## 6. Look and feel

- **Size type for how the demo is viewed.** It is shown scaled down inside a browser, not full screen. On a 1920 web
  canvas: body 16 px, small text 14, headings 19 to 30. On a 360 phone: 14 to 15 px, captions no smaller than 12.
  Fewer columns, bigger words.
- **Light and dark must look different, and both must be checked.** The light sign-in showed dark because the form
  side had no background, so the viewer's dark page showed through. Paint every area. Render the dark version too.
  A light hero gradient becomes a dark one when dark mode is derived from the colours.
- **More than one colour.** All-blue looked flat. Give stages distinct colours (never two blues), each advisor a
  colour of their own (their route, their avatar), and use the accent colour on purpose.
- **A calm map.** Draw land, water, a few parks, named main roads, quiet side roads and area names in small capitals.
  Then add what the map is for: each person's route in their colour, numbered stops, a legend, clusters with counts.
  Random street dashes were "not professional at all".
- **Design for 2026, not from the client's old app.** The insurer app I showed for the workflow is dated. Take the
  workflow from it, not its look. Look for current dashboards and sign-in pages online before designing.
- **The sign-in is the first screen a client sees.** Use a split screen: on one side the field as a scene (the brand
  mark sending signal, real moments as cards: "Eva checked in, 8 m from the client"); on the other a calm form.

## 7. Working with me on it

- **Show the flow in words first** when the business is new: the stages, who does what, what each step records. One
  question about it is cheaper than a rebuild.
- **Log every point I make** in the requests log as it arrives, and **record what I settle** in the repo's
  `docs/decisions.md` with my reason, in the same change.
- **The public repo holds no names.** Meeting notes, screenshots and requests with names live in a `notes\` folder
  next to the repo.
- **Render, read, then say done.** Run the full build, the text check, the link checker, and the PNG previews of every
  changed screen in light and dark. Look at them before telling me.

## 8. The link checker (prototype viewers)

```python
import json, re
for f in ("prototype.html", "alpha.html"):
    data = json.loads(re.search(r'(\[\{"key".*?\}\])', open(f, encoding="utf-8").read(), re.S).group(1))
    keys = {d["key"] for d in data}
    targets = [re.sub(r"^!(back|tab):", "", l[-1]) for d in data for l in d["links"]
               if not l[-1].startswith("!") or re.match(r"^!(back|tab):", l[-1])]
    print(f, "broken:", sorted({t for t in targets if t not in keys}),
          "unreachable:", sorted(keys - set(targets)))
```

`!back:` and `!tab:` links count as ways in. The screen the viewer opens on (a splash) is reached by the viewer itself; any other unreachable screen is a bug, sign-ins included.

The industry check (add to the build; `sector` per screen, the sign-in keys allowed to cross):

```python
bad = sorted({(d["key"], t) for d in data for l in d["links"]
              for t in [re.sub(r"^!(back|tab):", "", l[-1])] if t in sec and sec[t] != d["sector"]
              and not (d["key"] in SIGN_INS and t in SIGN_INS)})
print("Industry check:", "no link leaves its industry." if not bad else f"{len(bad)} crossings: {bad}")
```
