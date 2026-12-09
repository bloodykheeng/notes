# How a project folder is organised (new, or tidying an old one)

**For the AI agent.** Every client project on my PC is laid out the same way, so any agent (or developer) can open
one and know where things are. Use this when you start a project, and when I ask you to "organise" an old one. It
comes from SDS / MOPS, Letshego and the PPDA tidy-up (7 Dec 2026). Read with
[who-i-am-and-how-i-work.md](who-i-am-and-how-i-work.md) §5 and
[docs-and-requests-on-a-shared-project.md](docs-and-requests-on-a-shared-project.md).

## 1. The layout

```
D:\coding\new wave\<project>\                  the root folder (not a repo)
├── README.md                                  a one-table map of this folder
├── .vscode\settings.json                      git.scanRepositories, if I open the root (vscode/git-colours-for-nested-repos.md)
├── <project> old\                             only if a system was replaced: its repos + notes, read-only
│   ├── README.md                              what it was, stack, remotes, "no new work here"
│   ├── <old-api>\  <old-web>\                 the old repos, as they were
│   └── notes\
├── <project> new\                             (or straight at the root when there was no old system)
│   ├── <project>-workspace\                   ◀ the folder I open in VS Code; a git repo
│   │   ├── CLAUDE.md  README.md  WORK-PLAN.md (when there is a plan)
│   │   ├── <project>.code-workspace           one folder per repo, apps hidden in the root folder
│   │   ├── .gitignore  .ignore                ignore the app folders / but let search see them
│   │   ├── docs\decisions.md                  (+ plan-<topic>.md, requirements-sources.md)
│   │   ├── .claude\commands\handoff.md, handoffpass.md
│   │   ├── .claude\handoffs\YYYY-MM-DD-HHmm-<topic>.md
│   │   ├── <project>-laravel\                 own repo, own remote, git-ignored by the workspace
│   │   ├── <project>-nextjs\                  own repo
│   │   └── <project>-flutter\                 own repo, when there is an app
│   ├── deployment\                            servers, env files, logins, incidents (README.md first)
│   ├── changes\<YYYY-MM-DD> <who> changes\issues.md   each round of requests, with screenshots
│   ├── notes\                                 roles, flows, meeting notes, migration rules
│   ├── user manuals\
│   └── <project> local accounts.txt           test accounts
├── resources\                                 the client's documents: TOR, specs, reports, backups
└── templates (unused)\                        anything looked at and not used; say it is safe to delete
```

Examples: `D:\coding\new wave\mops sds\` (`sds old` / `sds new`), `D:\coding\new wave\letshego\`,
`D:\coding\new wave\ppda cms uganda\` (`ppda old` / `ppda new`), `D:\coding\new wave\oag\` (`oag old` / `oag new`,
three apps in the workspace).

**What goes inside a repo and what stays outside.** Code, `CLAUDE.md`, docs, decisions and handoffs are in a repo.
Logins, `.env` copies, client documents, screenshots, recordings, zips and backups are outside, in the root folder.

## 2. Secrets: never in a repo, a note or a reply

- Server, database and file-browser logins live in `deployment\*.txt` (and accounts in `*accounts*.txt`), which sit
  outside every repo. A doc or handoff **names the file**, never the value: "logins: `deployment/ppda new ssh and
  logins.txt`".
- Before the first commit of any workspace, grep the new files for the known passwords, tokens and server IPs. The
  result must be empty.
- A `deployment\README.md` (outside git) carries the environment table (web, API, which notes file), how to update
  code on the server, and incidents, with no passwords.

## 3. Git

- **SSH remotes for every project repo** (`git@gitlab.com:dbuwembo/<repo>.git`), never HTTPS with a cached
  password, and that includes the old, read-only repos in `<project> old\`. For each one:
  1. Test first: `git ls-remote git@gitlab.com:<owner>/<repo>.git`. Only if it lists branches,
     `git remote set-url origin git@gitlab.com:<owner>/<repo>.git`.
  2. `git fetch`, then `git rev-list --left-right --count origin/<branch>...<branch>` must be `0 0`.
  3. Repos owned by someone else (an old vendor's group, e.g. `omni-team` on OAG) switch too when `ls-remote` works;
     if it is refused, leave them on HTTPS and say so in `old\README.md`.

  ([../git/fix-https-token-error-switch-to-ssh.md](../git/fix-https-token-error-switch-to-ssh.md))
- **Which key works where.** My laptop key `~/.ssh/id_ed25519` is on my **GitLab** account (all client repos). It is
  **not** on GitHub, so `ssh -T git@github.com` says `Permission denied (publickey)`. These notes
  (`github.com/bloodykheeng/notes`) therefore **stay on HTTPS**, which is fine as long as push works (decided 9 Dec
  2026). Do not switch a GitHub remote to SSH without testing `ssh -T git@github.com` first: a switch that fails
  breaks my push.
- **Four repos** (workspace + API + web, + dashboard or mobile): a change across them is a commit in each. My branch
  (usually `farouk`), commit and push only when I ask.
- The workspace repo gets its own GitLab project (`<project>workspace`); creating it is mine to do, so `git init -b
  farouk` and leave the first commit until I say so. **GitLab usually creates the project with a template
  `README.md` on `main`** (one "Initial commit"). Do not force-push over it: `git fetch origin`, then
  `git reset origin/main` (keeps your files, puts `farouk` on top of that commit), replace the template README with
  ours, commit, `git push -u origin farouk`. Leave `main` alone; I set the default branch in GitLab if I want.
- After moving repos, `safe.directory` needs the new paths **and** loses the old ones:
  `git config --global --unset-all safe.directory '^<old path>$'`, so the global config does not fill up with dead
  folders.

## 4. Claude Code sessions follow the folder

Claude Code keeps each conversation as `~/.claude/projects/<slug>/<session-id>.jsonl` (a same-named
`<session-id>\` folder may hold tool results and subagent logs, and `memory\` holds that project's memories). The
`<slug>` is the absolute path of the folder Claude was opened in, with every character that is not a letter or digit
turned into `-`:

```
d:\coding\new wave\oag\oag new\oag-workspace   ->   d--coding-new-wave-oag-oag-new-oag-workspace
```

The drive letter keeps the case it was opened with: VS Code gives `d--`, a terminal often `D--`, so both can exist for
one folder. With a `.code-workspace`, the first folder (the workspace root) is the one that counts.

So **moving or renaming a folder hides its sessions**: Claude opened in the new place looks in a new slug folder and
finds nothing. When you reorganise:

1. List the old slug folders for the project: `ls ~/.claude/projects | grep -i <project>` (the root, each app folder,
   and any workspace).
2. **Copy, do not move**, every `*.jsonl`, its same-named folder if there is one, and anything in `memory\` into
   the new workspace's slug folder. The originals stay, so the old folder (if reopened) still has its history.
3. The session doing the reorganising is still being written to its old slug folder. Copy it last, at the very end,
   and say that anything after that point is only in the old folder.
4. Copied sessions show the **old paths** in their history. Say so in the handoff ("read `oag_laravel_api` as
   `oag new/oag-workspace/oag-laravel-api`").
5. Record the new slug folder in the handoff's "Where the record lives". Transcripts run to tens of megabytes: grep
   them, never read one whole.

Sessions are local to this PC; they are not in any repo. Handoffs (`.claude\handoffs\`) are what carries the state
to another machine or developer.

## 5. Tidying an old project (what PPDA and OAG taught)

1. **Look before moving.** For every repo: remote, branch, `git status --short`, ahead/behind. Anything uncommitted
   or unpushed is reported and left alone. Check nothing runs from the folders (dev servers, `php artisan serve`).
2. **Classify every loose file** before moving it: old system, deployment (logins!), changes (date it from the file
   time), notes, manuals, client resources, unused templates. Rename typos in file names only where it helps finding.
3. **Keep the app folder names** of an old project (they match its history, docs and the server folders); new
   projects use `<project>-laravel` / `<project>-nextjs`. Rename when I ask, or when the old names no longer say
   what the app is (OAG: `oag_nextjs_frontdash` became `oag-nextjs-web`, the citizens' site). Renaming moves the
   app's Claude sessions to a new `~/.claude/projects/<slug>`: copy the old `*.jsonl` there so they still show.
4. **Move safely on Windows.** Folders made under an older Windows account (owner shows as a bare `S-1-5-21-...`)
   refuse a whole-folder move to a new parent. PowerShell `Move-Item` then **falls back to copying file by file and
   stops halfway** at a hidden or read-only item (it split a repo's `.git` on PPDA). Instead:
   - `[System.IO.Directory]::Move(src, dst)` first: it is a rename, all or nothing.
   - If refused, create `dst` and move each child with `[System.IO.Directory]::Move` / `[System.IO.File]::Move`.
     **Recurse:** a child folder can refuse too (`vendor\` did on OAG, 9 Dec 2026), so apply the same rule to it,
     down to single files, which always move. A whole repo went across this way with no failures.
   - Then `git -C dst fsck --connectivity-only`, `git status --short` (must match what it was), and remove the empty
     source (clear the Hidden attribute on a leftover `.git` shell first).
5. **"Dubious ownership"** after the move: add `git config --global --add safe.directory '<new path>'` for each repo
   (forward slashes), as the old paths already had. Do not take ownership of the tree.
6. **Write the docs** of §1, a first `docs/decisions.md` (the layout, SSH, secrets), and a handoff that says what
   moved where, the state of every repo, what is open, and the message I give the next agent.

## 6. Old projects keep their own rules

Projects built before a rule in these notes existed are not "fixed" in passing. Their `docs/decisions.md` records
what they do instead, and it wins:

- **PPDA dates:** `Africa/Kampala`, no MySQL session pin, convert before saving. It works for the client and every
  stored date follows it, so the UTC rule does not apply there.
- Old framework versions, no `docs/`, few tests: make the change asked for in the code's existing style, and propose
  upgrades separately.

When you find a gap like this, ask me, then record the answer in that project's `decisions.md` and its `CLAUDE.md`
("State of the code"), so the next agent does not ask again.

## 7. Checklist

- [ ] Root `README.md` map; root `.vscode\settings.json` if I open the root.
- [ ] `old` / `new` split if a system was replaced, with `old\README.md`.
- [ ] Workspace: `CLAUDE.md`, `README.md`, `.code-workspace`, `.gitignore`, `.ignore`, `docs\decisions.md`,
      `.claude\commands\handoff.md` + `handoffpass.md` (copy the newest project's and change the repo names).
- [ ] Remotes on SSH (old repos too), each tested with `ls-remote` first; every repo's status the same as before the
      move; `safe.directory` has the new paths and not the old ones.
- [ ] Claude sessions copied from every old slug folder to the workspace's (this session last).
- [ ] `deployment\README.md`, no passwords; grep of new files for secrets is empty.
- [ ] A handoff note, and the message for me to paste to the next agent.
- [ ] When I say the GitLab project exists: `farouk` on top of its initial commit, first commit, push.
