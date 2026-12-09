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
