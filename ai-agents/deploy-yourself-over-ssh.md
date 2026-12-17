# Deploying it yourself over SSH: the agent runs the server

**For the AI agent reading this.** The normal playbook ([deploy-with-an-ai-agent.md](deploy-with-an-ai-agent.md))
has me run every command and paste the output back. This note is the other mode: I put the server's SSH login in a
text file on my machine and you run the whole deploy yourself, from your own shell, and report back. It was
written from the Elevate Pesa move (Nov 2026: a Laravel API + two pre-built React sites restored from a Hostinger
backup onto a fresh Contabo VPS, DNS, HTTPS and free mail, in one sitting). Everything in the normal playbook still
applies (study first, read-only first, house rules, secrets, docs at the end); this note adds what changes when
the keyboard is yours.

**How to use it (for me).** Put the login in the project's deployment folder (outside every repo) and say:

> Read `ai-agents/deploy-with-an-ai-agent.md` and `ai-agents/deploy-yourself-over-ssh.md` in my coding-notes and
> deploy `<project>`. The SSH login is in `<path to the txt>`. The code / backup is in `<folder>`.

---

## 1. Where things live on my machine

```
<project>/
├── <project>-workspace/      code repos + docs (a git repo of its own: README, CLAUDE.md, HANDOFF.md, docs/)
├── deployment/
│   ├── <provider>/           "<project> <provider> hosting.txt" (logins), server-env/ (production .env), mail txt
│   └── <old-provider>/       old notes, kept for reference
├── backups/                  hosting backups (files + SQL dumps)
└── flutter/ ...              anything else (signing keys)
```

The logins file is free text (mine are WhatsApp-style notes). Find the line you need; never quote it back.

---

## 2. Secrets: reading them without leaking them

- **Read the logins file with the Read tool or `sed -n 'Np'`** into a variable, never `cat` it into the output.
- **Never print any part of a secrets file to find its layout**, not even "the first word of each line" or the first
  25 characters: a password often sits alone on its line, so the "first word" is the whole password (this leaked a
  root password and an account password into a session). Ask the owner which line holds what, or count lines with
  `wc -l` and test a line by its use (does ssh log in?), printing nothing.
  When you need to look at a file that holds secrets, mask it first:

  ```bash
  grep -E '^[A-Z_]+=' .env | sed -E 's/^([A-Z_]*(PASS|SECRET|KEY|TOKEN|PRIVATE|CREDENTIAL|URL)[A-Z_]*)=.*/\1=***/'
  ```

  Mask `*_URL` too: `CLOUDINARY_URL=cloudinary://key:secret@cloud` slipped through a mask that only had
  PASS/SECRET/KEY.
- A password never goes into a command line, a heredoc that echoes, a commit or a reply. Move it **file to file**
  (a small Python script that reads the source file and writes the `.env`), and print only "updated N keys,
  password length 10".
- When I paste a password in chat, use it, do not repeat it, and remind me once at the end to change it.
- `.env` values starting with `#` or holding spaces must be quoted (`MAIL_PASSWORD="#..."`), or `#...` is read as
  a comment and the value is empty.

---

## 3. Getting in: password login without a terminal prompt

Your shell cannot type into SSH's password prompt, and `sshpass` / `plink` are usually missing on Windows. OpenSSH
8.4+ (Git for Windows ships it) can take the password from a helper program instead:

```bash
SP="<your scratchpad directory>"                       # session-only, never a repo
sed -n '14p' "<path to logins txt>" | tr -d '\r\n ' > "$SP/pw"; chmod 600 "$SP/pw"   # line 14 = the root password
printf '#!/bin/sh\ncat "%s/pw"\n' "$SP" > "$SP/ap.sh"; chmod 700 "$SP/ap.sh"

cat > "$SP/r.sh" <<EOF
#!/bin/sh
SSH_ASKPASS="$SP/ap.sh" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 exec ssh \
  -o StrictHostKeyChecking=accept-new -o PubkeyAuthentication=no -o PreferredAuthentications=password \
  -o ServerAliveInterval=30 root@SERVER_IP "\$@"
EOF
chmod 700 "$SP/r.sh"

"$SP/r.sh" 'hostname; uptime' < /dev/null          # every call ends with < /dev/null
```

- `scp` takes the same three environment variables and `-o` options.
- `< /dev/null` on every call: without it ssh can swallow your shell's stdin.
- Reading the password from a file (`cat`) instead of baking it into the script survives `$`, quotes and spaces.
- **Do not install your SSH key on my server without asking.** It is persistent access; the harness may block it
  (it did, as "unauthorized persistence"). Ask, or stay on the password helper.
- **Delete `pw`, `ap.sh` and `r.sh` when the job is done** (`rm -f`), and again after any later session that
  recreated them. Say in the final message that you did.

---

## 3b. The best way in: my key on the server, one command per round (PPDA, 7 Dec 2026)

When the server asks for a password **and a verification code** (2FA), the password helper above cannot get in,
and that is fine: the smoothest mode is a key. I add the agent machine's public key to the server myself (my
`~/.ssh/id_ed25519.pub` into `/root/.ssh/authorized_keys`, or `ssh-copy-id`), and from then on every round is
one command from the agent's own terminal: no password file, no helper scripts, nothing to delete afterwards.

- **Test it without ever prompting:** `ssh -o BatchMode=yes root@SERVER_IP 'hostname'`. BatchMode makes a missing
  key fail at once instead of hanging on a password prompt your shell cannot answer.
- **One round = one call with a script**, ending in its own checks. From PowerShell a single-quoted here-string
  passes the script untouched (`$`, quotes and all), and the closing `'@` sits at column 0:

  ```powershell
  ssh -o BatchMode=yes root@SERVER_IP @'
  set -e
  F=/root/backups/app_prod_$(date -u +%Y-%m-%d_%H%M)UTC_before-<change>.sql.gz
  mysqldump --single-transaction --quick --routines --triggers --events --set-gtid-purged=OFF <db> | gzip > "$F"
  gunzip -t "$F" && echo "gzip ok"; ls -l "$F"
  echo "tables in dump: $(zcat "$F" | grep -c '^CREATE TABLE')"
  zcat "$F" | tail -1                       # "-- Dump completed on ..."
  echo "$F" > /root/backups/LATEST
  '@ 2>&1
  ```

  From Git Bash the same works with `ssh ... 'bash -s' <<'EOF' ... EOF`. `2>&1` so errors come back with the output.
- **`scp -o BatchMode=yes root@SERVER_IP:<file> <local folder>`** brings a backup down to the project's
  `deployment/backups/` (outside every repo) the same way.
- **Read-only first, still.** A survey round (sites, folders, git remote and branch, `.env` **key names only**
  with `cut -d= -f1`, ports, disk, memory) before any change. Never `cat` an `.env`.
- **Back up the production database before every production deploy**, check the dump (gzip test, table count
  equals the live count, "Dump completed"), and keep a copy off the server.
- **Is a passwordless key a risk?** The server is no weaker: key login is safer than a password, and the 2FA
  password route still guards everyone else. The risk moves to the private key on my PC: anyone who gets that file
  is root on the server. So give the key a passphrase (`ssh-keygen -p -f ~/.ssh/id_ed25519`, with the Windows
  `ssh-agent` service so it is typed once per boot), never copy it to another machine, and take the line out of
  `authorized_keys` if the PC is lost or the project ends.
- The rule above still holds: **you never put a key on my server yourself.** I add it; you use it.

---

## 4. The order of work (what worked)

1. **Study locally** (normal playbook, Phase 0). For a restore from a hosting backup also:
   - the backup's `public_html` per domain, its `.env` (masked), `composer.lock` (PHP version), `.git` (which
     commit is live, and compare it with my local repo: `git log --oneline <live>..HEAD`);
   - which front-ends are **pre-built**: grep the build for the API URL baked in
     (`grep -rhoE 'https?://[a-z0-9.-]*example\.com[^"]*' build/static | sort | uniq -c`). If it is already the
     production URL, upload the build as is, no rebuild;
   - `grep -rn "env(" app routes`: anything there makes `config:cache` / `optimize` unsafe (it returns `null` once
     config is cached). Elevate Pesa reads Firebase credentials that way: cache routes and views only.
   - the SQL dump's first line: a MariaDB 11 dump starts with `/*M!999999\- enable the sandbox mode */`, which the
     MySQL 8 client rejects. `tail -n +2` it before import.
2. **Read-only server round** (OS, RAM, disk, ports, services, DNS of every hostname, **the timezone**). A fresh box
   answers "nothing installed" in one call. `timedatectl`: Contabo's images default to **`Europe/Berlin`**, and MySQL
   follows the OS, so a database moved from a UTC host reads every `TIMESTAMP` 1-2 hours late (Elevate Pesa, found
   14/11/2026, after the import). Set the box to UTC before installing MySQL (`timedatectl set-timezone UTC`), and pin
   the app's connection to UTC anyway (`dates-and-timezones-with-an-ai-agent.md`, trap 7).
3. **Check DNS before you need it.** If the hostnames do not resolve, find out why now (section 5); the server
   work can go on while I fix DNS.
4. **Install in the background** (`run_in_background`), and package uploads meanwhile:
   - `tar` on Windows reads `C:/...` as a remote host: use **`tar --force-local`** (or relative paths).
   - Leave out `vendor/`, `node_modules/`, old `*.zip`, logs, cached sessions/views and the old `.env`; keep `.git`
     so the server can `git pull` later.
   - `DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a` and `-o Dpkg::Options::=--force-confold` so apt never
     stops to ask.
5. **One block per step, each ending with its check** (firewall + fail2ban, DB create + import with row counts,
   extract + ownership, composer, migrate status, caches, nginx `-t`, local `curl -H "Host: ..."` per site).
   Tarballs extracted as root keep Windows uids: `chown -R root:root` the tree first, then `www-data` on
   `storage`, `bootstrap/cache` and upload folders.
6. **HTTPS** once DNS answers: one `certbot --nginx --redirect --non-interactive --agree-tos -m <email> -d ...`
   for every name, then `certbot renew --dry-run`.
7. **Verify from outside** (your machine, not the server): every URL's status, `/.env` 403/404, a JSON endpoint
   with real data, a CORS preflight from the web origin, `http` → `https` redirect.
8. **Clean up**: delete the env file and DB-password SQL from the server's upload folder, the helper files on your
   side, and say what is left (`/root/<project>-upload/` with the tarballs and dump) for me to delete.
9. **Docs and commit**: `docs/deployment.md` (+ redeployment), `HANDOFF.md`, README/CLAUDE.md links, in the
   workspace repo; scan the staged diff for secrets; commit and push when I asked.

Env files: build them locally in `deployment/<provider>/server-env/` from the old `.env` (production values, fresh
DB password via `openssl rand -hex 20`, daily logs), then `scp` + `install -o root -g www-data -m 640`. Back up the
live `.env` to `/root/` before replacing it.

---

## 5. DNS: the traps

- **Nameservers moved but nothing resolves.** Ask the registry and then the new nameserver directly:

  ```bash
  dig +norec NS example.com @a.gtld-servers.net        # who the .com registry delegates to
  dig example.com @ns1.provider.net | grep status      # REFUSED = the provider has no zone for it yet
  ```

  On Contabo, pointing the domain at `ns1/2/3.contabo.net` is not enough: someone must **create the DNS zone** in
  the panel (Network → DNS Management → Create DNS zone, pick the server's IP). Contabo's template then adds `@`,
  `www`, `mail`, `*` A records and an MX to `mail.<domain>`; add the other subdomains (`api`, `admin`...) as A
  records.
- That auto MX points at **your** VPS, which runs no mail server. Replace it when mail is set up
  ([../integrations/free-email-with-maildog.md](../integrations/free-email-with-maildog.md)).
- Contabo's form: an **empty Name means the domain itself**; a number typed in Name creates `10.example.com`.
- Check resolution from more than one place: the provider's nameserver, `8.8.8.8` and `1.1.1.1`
  (`getent ahostsv4` on the server, or `https://dns.google/resolve?name=...&type=A`).
- Find the registrar with RDAP when asked "do they already have email there?":
  `curl -s https://rdap.verisign.com/com/v1/domain/example.com`. Once the nameservers moved, the registrar's own
  records (and any free email they gave) no longer count.

---

## 6. Windows-side traps

| Trap | Fix |
| --- | --- |
| `tar: Cannot connect to C: resolve failed` | `tar --force-local` |
| `mv: Permission denied` moving a folder you once `cd`'d into | a shell still holds it; retry with PowerShell `Move-Item`, or move children |
| `git` "dubious ownership" on old repos (copied from another PC) | `git -c safe.directory=* <cmd>` for read-only checks; do not change global config unasked |
| Backslashes vanish inside a quoted heredoc that writes Python | write the line with the Edit tool, or use `chr(92)` |
| `gh` not installed, GitHub SSH key not accepted | push over HTTPS (the credential manager has the token) |
| Long `du`/`grep` over a backup times out at 2 min | run it in the background, read the output file later |
| `git push` to GitLab or GitHub hangs with no output (a network blip) | `timeout 90 git push ...` per repo and read `git status -sb` after; a chained `push && next step` stalls everything behind it |

---

## 6b. Adding an app to a box that already runs another (Letshego on GiftNest's, 16 Nov 2026)

- **Read the neighbour's deployment doc first** (its ports, pm2 names, Supervisor programs, crontab, certificate),
  then confirm with `ss -ltnp`, `pm2 jlist`, `supervisorctl status`, `certbot certificates`. Pick the next free ports
  (GiftNest had 3000/3001 and 8080/8081, so Letshego took 3002 and 8082) and name everything after the new domain.
- **Touch nothing of the neighbour's**: its own `--cert-name` certificate for the new names (never `--expand` the
  neighbour's), the crontab line **added** (`(crontab -u www-data -l | grep -vF "$D"; echo "$LINE") | crontab -u
  www-data -`), `supervisorctl reread && update` (never `restart all`), `pm2 save` (pm2 startup already exists).
- **Short on memory for `next build`?** Offer a swap file (`fallocate -l 4G /swapfile`, fstab, `vm.swappiness=10`)
  instead of stopping a live neighbour: Letshego's build peaked at ~220 MB of swap with GiftNest's four apps up.
- **Reuse what the box already has, server side**: the neighbour's GitLab key may already read your repos
  (`git ls-remote` tells you); its mailbox can be copied into your `.env` on the server with a short Python that reads
  one file and writes the other, printing only "8 keys filled".
- **`ssh`/`git` inside a `bash -s` heredoc read the rest of your script from stdin**: the round stops silently half
  way. End every nested call with `< /dev/null`.
- **`pm2` over a non-interactive ssh call is "not found"** when Node came from nvm: `source ~/.nvm/nvm.sh` first in
  the same call (and `pm2 describe <name>` beats parsing `pm2 jlist`, which prints nothing without nvm).
- **Rebuilding demo data with `migrate:fresh` logs "Table 'cache' doesn't exist"** for the seconds the tables are
  gone: the worker and Reverb poll the cache. Restart them right after and count errors only from after the restart
  (Letshego: three lines at the rebuild, none after).
- **Editing create migrations in development means the test server cannot `migrate` forward** (Letshego, 1 Dec 2026:
  a new table and columns moved off a table, all written into the create migrations). The redeploy is a rebuild:
  `migrate:fresh --seed` plus the demo seeder, which wipes whatever testers entered. That is the user's decision, asked
  plainly before running it (the agent's own guard refused it until asked). Then: back up `.env` first, add the new
  keys the code reads (diff `.env.example` against the server's `.env` by key name, never printing values), rebuild,
  restart the queue worker and Reverb by name, and check sign-in, `/up`, workers and logs. Write the redeploy into the
  project's redeploy doc with the date and the commits.
- **tinker as the web user:** `sudo -u www-data env HOME=/tmp php artisan tinker ...` (a `HOME=/tmp` before `sudo`
  does not pass through).
- **Prove the whole path from outside with a script**: CORS preflight, sign-in step 1 and 2 (a bypass code read from
  the env file inside the script, never printed), a scoped list, logout; a WebSocket handshake with curl
  (`Upgrade: websocket` → 101).
- **Found a problem in the neighbour?** Write it a note in coding-notes (`project-inbox/<project>/`), do not fix it from
  here (GiftNest: no MySQL UTC pin on a `Europe/London` box).

---

## 7. What to report to me

After each phase, a few lines in plain words: what was done, what the check printed (numbers: tables, rows, latest
order date), what needs me (a DNS zone, an email decision), what is risky. At the end: the URLs that work, the
admin login (verify it against the restored hash with `password_verify` locally, do not guess), open items in
order, where the docs are, and the reminder to change passwords that passed through chat or plain-text files.
