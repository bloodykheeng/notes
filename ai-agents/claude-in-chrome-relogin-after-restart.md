# Claude in Chrome: "Browser extension is not connected" after every restart (Windows)

Seen 2026-12-04: Windows 11 26H2, Chrome 158, Claude in Chrome v1.0.110, Claude Code 2.1.317 (VS Code extension).

## Symptom

After a PC restart, Claude Code's browser tools (`mcp__claude-in-chrome__*`) fail with "Browser extension is not
connected. Please ensure the Claude browser extension is installed and running ... logged into claude.ai with the
same account as Claude Code". claude.ai itself and Claude Code are still logged in.

## Cause and fix

The extension loses its own sign-in on every full Chrome restart (since extension v1.0.90; known bug
[anthropics/claude-code#97344](https://github.com/anthropics/claude-code/issues/97344); it can also lapse after an
auto-update, [#111789](https://github.com/anthropics/claude-code/issues/111789)). Fix each time: Chrome toolbar >
Claude icon > side panel > **Log in** > approve "Claude for Chrome would like to connect to your Claude chat
account". The very next tool call from Claude Code then works, no Claude Code restart needed.

Don't keep retrying in Claude Code: after 2 failures, ask the user to log in to the side panel.

## What else the extension can't do (feature requests filed 2026-12-04)

- **Only Google Chrome.** Microsoft Edge and other Chromium browsers aren't supported targets (Claude Code registers
  its native messaging host for Chrome only). Request:
  [#114073](https://github.com/anthropics/claude-code/issues/114073). The same request for the desktop app's Cowork
  ([#34909](https://github.com/anthropics/claude-code/issues/34909)) was closed as not planned.
- **Only the browser.** Claude Code (CLI / VS Code) on Windows can't control the rest of the desktop (Settings,
  installers, admin dialogs). Computer use exists in the Claude desktop app, not in Claude Code. Request:
  [#82300](https://github.com/anthropics/claude-code/issues/82300) (+1 comment added).
- Our comment on the logout bug, with the suggestion to reuse the Claude Code login:
  [#97344 comment](https://github.com/anthropics/claude-code/issues/97344#issuecomment-7421591809).

## Switching Claude accounts (16 Dec 2026)

Switching the Claude account in Claude Code (and in Chrome's side panel) left the session with **no browser tools at
all** ("Browser extension is not connected", then the tools vanished from the session); `list_connected_browsers`
returned nothing. Running the chrome skill again does not help. What worked: restart VS Code (the user did), or
`/chrome` to reconnect. After 2 failures, say so and ask, don't loop.

Artifacts published to claude.ai belong to one account: after a switch they "get lost" and their comment monitor
stops ("couldn't restart in this session"). **Make artifacts as local files** (HTML or Markdown in the project's
docs) and publish only when asked.
