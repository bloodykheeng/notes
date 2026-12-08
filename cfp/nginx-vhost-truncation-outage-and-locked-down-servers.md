# A 0-byte nginx vhost, and working a locked-down server without root

How a config file emptied in August took a production API down in December, why nobody
saw it for three months, and how to diagnose and repair a box you no longer have `sudo su`
on. Ubuntu 24.04, nginx, PHP-FPM, Laravel, Next.js, supervisor, pm2.

Companion to [apache-to-nginx-migration-on-cfp-servers.md](apache-to-nginx-migration-on-cfp-servers.md)
(the August migration) and [../security/php-node-security-patch.md](../security/php-node-security-patch.md)
(patching PHP and Node).

The scripts are in this folder: `fix-cfp.sh`, `fix-cfp-wrappers.sh`,
`audit-cfp-patches.sh`, `test-cfp-mail.sh`, `cfp-checkup.sh`, `cfp-checkup2.sh`.

---

## 1. The symptom

An API domain started answering with the **HTML of a different site on the same box** —
`Vary: rsc, next-router-state-tree` and `_next/static` chunks, where JSON was expected.
`laravel.log` was empty, because Laravel was never reached.

The app itself was fine: it booted from the CLI, the database connected,
`route:list` showed the route. Nothing was wrong with the code.

## 2. The cause

```
/etc/nginx/sites-available/api.example.com   0 bytes
```

The vhost file had been truncated to zero **three months earlier**.

Three things combined to hide it:

**nginx holds its configuration in memory.** A config emptied on disk keeps working until
the next reload or restart. The running process had loaded the vhost before the file was
emptied. The damage and the symptom were three months apart.

**Nobody could read the config.** After an administrative partition, web admins had no
read access to `/etc/nginx/sites-available`. The one check that would have caught this was
unavailable to the people watching the box.

**The health check script had been dead for months** — see §5.

When nginx eventually restarted, it re-read an empty file, found no `server` block
matching that `Host`, and fell through to the first vhost on port 443.

> `sites-enabled/*` loads in **alphabetical order**, and an unmatched `Host` goes to the
> first vhost on that port. `api.example.com` sorts after `example.com`, so the frontend
> answered every API request.

### Diagnosing it

```bash
# Which vhost is actually answering?
curl -sI https://api.example.com/health | grep -i vary

# Any empty vhost files? This is the whole check.
for f in /etc/nginx/sites-enabled/*; do
  t=$(readlink -f "$f")
  printf '%-40s %8s bytes\n' "$(basename "$f")" "$(stat -c %s "$t" 2>/dev/null || echo 0)"
done
```

A Laravel app with CORS configured answers `Vary: Origin`. A Next.js app answers
`Vary: rsc, next-router-state-tree`. That one header tells you which app you reached.

### The lesson

**A config file not in version control will eventually be lost, and you will not notice.**
Archive `/etc/nginx` and commit the vhosts:

```bash
sudo tar czf /root/nginx-configs-$(date +%F).tar.gz \
  /etc/nginx/sites-available /etc/nginx/nginx.conf /usr/local/sbin/oag-*
```

`tar: Removing leading '/' from member names` is not an error — tar strips the leading
slash so extracting cannot overwrite the real `/etc`. Restoring therefore needs an
explicit `-C /`.

---

## 3. Repairing it safely

The shape worth copying: **back up, derive values rather than hardcoding them, test, roll
back automatically.**

```bash
STAMP=$(date +%F-%H%M); BK=/root/backup-$STAMP
mkdir -p "$BK" && cp -r /etc/nginx "$BK/nginx"

# Read the cert out of a vhost that works, rather than guessing paths
CERT=$(grep -rhRm1 -E '^[[:space:]]*ssl_certificate[[:space:]]' \
         /etc/nginx/sites-enabled/ | awk '{print $2}' | tr -d ';' | head -1)
[ -n "$CERT" ] && [ -f "$CERT" ] || { echo "ABORT: cert not found"; exit 1; }

# ... write the vhost ...

if nginx -t; then
    systemctl reload nginx
else
    cp "$BK/nginx/sites-available/api.example.com" /etc/nginx/sites-available/
    echo "CONFIG REJECTED - ROLLED BACK"; exit 1
fi
```

Two bugs bit us writing exactly that, both worth memorising:

**`grep -r` does not follow symlinks. `grep -R` does.** `sites-enabled` is entirely
symlinks, so `grep -r` over it silently matches nothing. (Already in the gotchas table of
the patching note — and it still caught us twice in one session.)

**`grep -m1` caps matches per *file*, not overall.** Three vhosts carrying
`ssl_certificate` produced a three-line value that then failed `[ -f ]`, reported as
"could not resolve cert path". Pipe through `head -1`.

---

## 4. Working without `sudo su`

A reasonable partition: separate accounts for web application, infrastructure and
security, with web admins limited to allow-listed wrapper scripts.

```
%web-admins ALL=(root) NOPASSWD: /usr/local/sbin/app-web-health,
                                 /usr/local/sbin/app-web-restart *,
                                 /usr/local/sbin/app-laravel *,
                                 /usr/local/sbin/app-frontend *
%web-admins ALL=(root) PASSWD:   /usr/local/sbin/app-web-apt *
```

Read `sudo -l` first — it lists exactly what you can run. Then read the scripts
themselves; they are plain shell and the allow-list inside them is usually the real
constraint.

**The trailing `*` matters.** `app-web-restart *` accepts any argument, so a new target
added *inside* the script works immediately. Only genuinely new script names need
sign-off. That is the cheap way to extend capability without reopening the sudoers
conversation.

### What such a setup usually forgets

In our case the wrappers covered restart, artisan and frontend build, but not:

- **reading config** — no way to see an nginx vhost at all
- **pulling code** — no deploy path
- **editing `.env`**

For env edits, do not write a custom script. Ask for `sudoedit`:

```
%web-admins ALL=(root) sudoedit /var/www/app/.env
```

It copies the file out, lets you edit as yourself, copies it back with ownership and mode
intact, and logs the whole thing. It cannot be turned into a general root shell, which is
the argument that lands with a security team.

### Partitioning visibility is the mistake

Partitioning *authority* is right. Partitioning *visibility* means the people closest to a
problem cannot see it. Read-only access to configuration costs nothing and is exactly what
was missing here.

---

## 5. Health-check scripts that lie

The one on this box, dead for months:

```bash
set -euo pipefail
systemctl is-active apache2 php8.3-fpm ... || true
apache2ctl configtest     # command not found — and -e exits here
curl ... /api/health      # never ran, not once
```

Two faults compounding: a command that does not exist (the box had moved from Apache to
nginx and the script was never updated), and `set -e` turning that into a silent early
exit. Everything below line 5 had not run in months, and because the script still printed
plausible output before dying, nobody noticed.

**`set -e` in a health check is a bug.** One failed check must not stop the rest. Use
`set -uo pipefail` and let each check report for itself.

Worth checking in any inherited script: does it name services that still exist on this
box? Apache-era templates outlive Apache.

---

## 6. Diagnostics that silently do nothing

Three separate times a diagnostic produced confident, meaningless output.

### `artisan tinker` cannot run as the web user

```
ErrorException: Writing to directory /var/www/.config/psysh is not allowed.
  at vendor/psy/psysh/src/ConfigPaths.php:331
```

psysh wants a writable `HOME`, and `www-data`'s is `/var/www`. It dies before executing
anything, so a diagnostic built on `tinker --execute` reports nothing and looks like a
configuration problem. Worse, a shell variable captured from it becomes the error text —
ours tried to open a TCP connection to a hostname made of a stack trace.

Boot the framework directly:

```php
<?php
require '/var/www/app/vendor/autoload.php';   // MUST come first
$app = require '/var/www/app/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

// config() now works
echo config('mail.mailers.smtp.host'), PHP_EOL;
```

Omitting `vendor/autoload.php` gives
`Class "Illuminate\Foundation\Application" not found` — which is how we broke it the first
time.

### Suppressing stderr hides the answer

Round 1 ran `apt-get update -qq 2>/dev/null` and so never saw the error that explained the
entire problem. **Diagnostics should be loud.** Save the quiet flags for scripts whose
output you do not read.

### `tail -40` on a report you have not seen yet

Trimming output before you know what is in it removes the part you needed.

---

## 7. apt silently freezing a repository

A box was running a PHP version months behind a published security fix, and
`apt list --upgradable` offered **no PHP package at all**. `apt-cache policy` showed
`Candidate:` equal to `Installed:`, which reads exactly like "no update exists".

The repository was reachable the whole time. apt fetched its metadata and then refused to
use any of it:

```
E: Repository 'https://ppa.launchpadcontent.net/ondrej/php/ubuntu noble InRelease'
   changed its 'Label' value from 'PPA for PHP' to 'PPA for PHP (deprecated)'
```

**apt drops an entire repository when its release metadata changes, until a human
acknowledges it.** Nothing else reports this as a problem — the only symptom is that
updates stop appearing.

```bash
sudo apt-get update --allow-releaseinfo-change
apt-cache policy php8.2-fpm php8.3-fpm
```

Recognise this on sight. A machine can sit unpatched for months with no other signal.

## 8. `unattended-upgrades` that does nothing

Reported `active`, with hundreds of packages pending. Both halves were broken:

**It did not finish.** The last log entry was a `Packages that will be upgraded:` line
naming ~300 packages, with no completion line and those packages still pending days later.

**Its scope excluded the thing that most needed patching.** `Allowed-Origins` lists only
distribution origins:

```
Unattended-Upgrade::Allowed-Origins {
    "${distro_id}:${distro_codename}";
    "${distro_id}:${distro_codename}-security";
    ...
};
```

A third-party PPA — which is where PHP comes from on most Laravel boxes — is **not**
covered. Even a healthy unattended-upgrades would never have touched it.

```bash
systemctl is-active unattended-upgrades
tail -30 /var/log/unattended-upgrades/unattended-upgrades.log
grep -A10 'Allowed-Origins' /etc/apt/apt.conf.d/50unattended-upgrades
apt list --upgradable | wc -l      # the reality check
```

**"Automatic updates are on" is not evidence that anything is being updated.** Check the
log and count what is pending.

---

## 9. Queueing mail without leaking secrets

Login felt broken: the request waited on SMTP *and* on an SMS gateway before replying.

Two independent fixes:

**Give the HTTP client an explicit timeout.** `Http::get()` with none inherits Laravel's
30-second default, so a slow gateway holds the whole request:

```php
Http::connectTimeout(5)->timeout(10)->get($url, $params);
```

**Queue what the caller does not read.** An SMS gateway result nobody inspects has no
business in the request path.

### The part that is easy to get wrong

Queued job payloads are stored **in cleartext** in the `jobs` table, and in `failed_jobs`
indefinitely after a failure. If the payload carries an OTP code or a newly issued
password, queueing it writes that secret into the database:

```php
use Illuminate\Contracts\Queue\ShouldBeEncrypted;

class SendEmailNotificationToUsersJob implements ShouldQueue, ShouldBeEncrypted
```

Mailables queued with `Mail::to()->queue()` support the same interface —
`SendQueuedMailable` propagates it from the mailable. Workers decrypt transparently, and a
queue dashboard still shows class, status and failure exception; only the payload body
becomes opaque.

Check what is already sitting in `failed_jobs` before enabling this — old rows predate it.

### Two consequences to accept deliberately

**Queueing login OTP makes logins depend on a running worker.** A stalled queue stops
being "notifications are late" and becomes "nobody can log in". Only do it with queue
monitoring in place.

**Errors move from invisible to visible.** A `Mail::send` inside `try/catch` that threw on
an undefined blade variable was logged as "email failed" and ignored for years. Queued,
the same fault becomes a failed job on a dashboard. That is an improvement, but expect a
burst of newly visible failures and pass every variable the blade reads.

---

## 10. Getting scripts onto a box you cannot reach

Both of these cost real time.

**Long scripts pasted into a terminal get mangled.** A heredoc pasted directly collided
with the commands after it; nothing ran, and it was not obvious that nothing had run.
Either `nano /root/script.sh`, paste, save, then `bash /root/script.sh` — or download it.

**Mail gateways reject messages whose body looks like shell.**

```
550 5.7.1 This message is blocked due to security reason
```

So: commit the script, send a link and a checksum.

```bash
cd /root
curl -fsSL https://raw.githubusercontent.com/<user>/<repo>/<commit-sha>/path/script.sh -o script.sh
sha256sum script.sh      # compare against the one you were sent
less script.sh           # read it
sudo bash script.sh
```

**Pin the commit SHA, not the branch.** A `main` URL fetched before the push is 404-cached
by GitHub's CDN for about five minutes, so the fix appears broken after you push it. A
SHA URL skips that and pins the exact bytes the checksum covers.

**Download, read, then run. Never pipe to `bash`.** On a box under security review, "run
this thing I sent you" has to be checkable — and the person running it is often not the
person who wrote it.

---

## 11. Checking for compromise before you patch

When a vulnerability is unauthenticated and exploited in the wild, patching is not enough:
it does not remove something already inside. The full procedure is §2.2 of
[../security/php-node-security-patch.md](../security/php-node-security-patch.md). The
constraint worth repeating:

**Run it before any `git pull`.** A pull rewrites file timestamps and hides exactly what
the check looks for.

What a clean result looks like: no `.php` modified since the disclosure date outside
`vendor/` and caches; nothing executable under `storage/` or `public/`; `git status` clean
or showing only your own work; crontabs holding only your scheduler and system entries; no
unexpected processes owned by the web user; no unexplained listening ports; SSH logins you
recognise.

---

## 12. Gotchas table

| Symptom | Cause | Fix |
| --- | --- | --- |
| API domain returns another site's HTML | vhost file empty or missing; unmatched `Host` falls to the alphabetically first vhost on that port | restore the vhost; check `Vary` to confirm which app answered |
| Service works fine but its config file is empty | nginx holds config in memory until reload | never assume a running service proves its files are intact |
| `grep -r` over `sites-enabled` matches nothing | those are symlinks; `-r` does not follow them | `grep -rhR` |
| Cert path "not found" though it exists | `grep -m1` caps per file; several matches became a multi-line value | pipe through `head -1` |
| Health check reports less than it used to | `set -e` plus one failing command exits early | `set -uo pipefail` |
| `Writing to directory /var/www/.config/psysh is not allowed` | `artisan tinker` needs a writable `HOME`; `www-data`'s is not | boot the framework directly via `vendor/autoload.php` |
| `Class "Illuminate\Foundation\Application" not found` | `bootstrap/app.php` required without the Composer autoloader | `require vendor/autoload.php` first |
| `apt` offers no newer package though one is published | repository frozen after a `Label`/`Origin` change | `apt-get update --allow-releaseinfo-change` |
| `unattended-upgrades` active, hundreds of packages pending | the run never finishes, and/or `Allowed-Origins` excludes the PPA | read its log; add the PPA origin |
| Login or user creation takes many seconds | request waits on SMTP and/or an untimed outbound HTTP call | set timeouts; queue what the caller does not read |
| Secrets visible in `jobs` / `failed_jobs` | queue payloads are cleartext by default | `implements ShouldBeEncrypted` |
| Raw GitHub URL 404s right after pushing | CDN cached the pre-push negative response (~5 min) | use a commit-SHA URL |
| Pasted heredoc appears to do nothing | it collided with the commands after it | paste into an editor, or download the script |
| Mail with shell commands rejected `550 5.7.1` | gateway filters command-like bodies | send a link and a checksum |
| `tar: Removing leading '/' from member names` | not an error; tar strips it so extraction cannot overwrite `/etc` | restore with an explicit `-C /` |
