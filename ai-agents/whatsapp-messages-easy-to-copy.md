# Messages for WhatsApp that survive copy and paste

**For the AI agent.** When I ask for "a message for Zed" or "a message for the group", I paste it into WhatsApp.
Markdown does not survive that: the chat window renders `- item` and `> quote` as bullets and boxes, and the copy I
take from it loses them, so the message lands as one block of text (28 Nov 2026: "when I copy and paste to WhatsApp the
bullets go away"). Write it so it pastes as it reads.

**It happened again on 9 Dec 2026 (NICE)**: an agent gave the messages for Marvin and the group as rendered Markdown,
with no copy button; pasted, they lost every break and indent ("you make the same mistake day by day"). This note
existed, but nothing made the agent read it. Since then the rule is also in the global `C:\Users\bk\.claude\CLAUDE.md`,
which every Claude Code session loads, whatever the project. If you are another kind of agent, put it in your own
always-loaded instructions.

## How to write it

- **Plain text only.** No Markdown lists (`- `, `1. ` with indents), no `>` quotes, no tables, no headings (`#`).
- **Bullets are the character `•`** at the start of the line, not a dash that a renderer turns into a list.
- **WhatsApp's own formatting** where it helps: `*bold*` for a short heading line, `_italic_` rarely. Numbered
  sections as `*1. Pull our work first*` on their own line, then plain lines.
- **A blank line between sections**, short lines, no em dashes (my rule everywhere).
- **Paths and branch names as plain words** (`docs/people/zed/`), not in backticks: WhatsApp shows backticks as they
  are. Never a secret, a password or a key; say "I'll send it privately".
- **Who it is for, in my reply, not in the message:** one line before it, "Written for: ...".

## How to hand it over

1. Put each message **inside a fenced code block** in the reply (three backticks, no language). The box shows the text
   exactly as typed, `•` and `*` included, and copying from it keeps the line breaks.
2. **Also save it as a `.txt` file** in the project's `deployment/` folder (outside the repos), named with who and the
   date: `whatsapp message for zed - 1.0.11 released (2026-11-28).txt`, so I can open it in Notepad and copy from there.
3. One message per box and per file. If it replaces an older message, say so in the reply.

## Example

```
Hi team, *MRDRS 1.0.11 is ready to test*. Install it over the old one.

*What's new*
• Changes show up on other computers within seconds
• Phones get notifications even with the app closed

Please report anything odd with a screenshot and the time. Thank you!
```

## The two messages every release needs (from Letshego, 16 Dec 2026; use them on every project)

Each release has **two** messages, both written as the owner sent them for Letshego. Keep the section order; fill the
`<...>` parts. Test accounts and passwords go only in the testers' message, and only for a **test** server; the
developer's message never carries a secret ("with me privately").

**1. The testers' group: "new version ready for testing"**

```
Hello team 👋

*<App>: new version ready for testing*

The web dashboard and the Android app (version <x.y.z (build)>) are updated on the test server. Please test them with the accounts below and send what you find.

*Links*
🌐 Dashboard: <url>
📱 Android app: <apk url>
💻 Windows: <installer url>

<How to install: over the old one; what to do if the phone refuses.>

*What we have worked on since <date of the last message>*

The app
1. <change in the user's words: what they will notice>
2. ...

The dashboard
1. ...

*Test accounts*
Sign in with <how: facility code, username, password, code>.

*<Role>*
<username>

*Password (every account)*
<test-only password>

*Please try*
1. <role>: <the main walk-through for that role>
2. Offline: <turn off data, work, turn it back on, check it was sent>

🐞 *How to send what you find*
Please put everything in one Word document and send the document (not loose screenshots in the chat). For each issue write:
1. A short title, numbered (Issue 1, Issue 2 ...)
2. Phone or web, and the account you used
3. The steps you took, one per line
4. What you expected, and what happened instead
5. The screenshot(s), pasted right under that issue

Name the file with your name and the date, for example <App> test - Your name - <date>.docx.

Thank you 🙏
```

**2. The other developer and their agent: "ready, and the notes for your agent"**

```
*<App> <version>: ready, and the notes for your agent*

Hi <name>, the app is on <version> and everything is pushed to the <branch> branch of <the repos>. The test server runs the same code. <What was tested, on what.>

*Links*
• App (test server): <url>
• Dashboard: <url>
• Code: <repo url and branch>
• <Shared sheet or tracker, if any>

<Install note: over the earlier builds; unsent work is kept.>

*What changed since <the last build they had>*
1. <change, as a developer needs it: the rule, the endpoint, the screen>
2. ...

*For your agent*
Tell your agent to pull the <branch> branch and read these first, in this order:
1. <the repo's CLAUDE.md, the sections that matter>
2. <the dated hand-over in docs/<person>/>
3. <the data-flow or architecture note>

Checks: <tests that pass, devices tried>. <The passwords, env files and signing key are with me privately.>
```

Save each one as a `.txt` in the project's `deployment/` folder (with who and the date), as above.
