# Deploying when no git route works — and why your script said the wrong thing

Six failed deploys to a locked-down server, December 2026. The code change was eighty
lines. Getting it onto the box took five hours, and four of those were spent debugging
the wrong system because a diagnostic threw away the evidence.

Generic. Replace `/srv/app` and `appuser` with your own.

---

## 1. The bug that cost the most: a diagnostic that discards stderr

```bash
# Don't do this.
sudo -u appuser git -C /srv/app ls-remote --heads origin >/dev/null 2>&1 \
    && echo "OK" || echo "REJECTED"
```

Every possible failure prints the same word. A bad token, a token scoped too narrowly,
an account with no membership, a proxy, a TLS error and **a repository owned by the
wrong user** are indistinguishable.

In this case it was the last one. An earlier `git pull` had been run as root, so
`/srv/app/.git` belonged to root. git refuses to operate in a tree owned by another
user and never made a network request at all. The script reported `REJECTED`, three
perfectly good tokens were blamed, two were revoked and regenerated, and an hour went
into reading GitLab's permissions model.

```bash
# Do this.
if sudo -u appuser git -C /srv/app ls-remote --heads origin 2>&1 | sed 's/^/  /'; then
    echo "  authenticates OK"
else
    echo "  Failed. The message above is the real reason -- read it."
fi
```

**A script whose failure mode is one unexplained word is worse than no script.** It
doesn't leave you where you started; it sends you confidently in the wrong direction.

---

## 2. Test the credential somewhere you control, first

One command, on your own machine, before you involve anyone else:

```bash
git -c credential.helper= ls-remote https://oauth2:TOKEN@gitlab.com/group/project.git
```

`-c credential.helper=` is the important part. Without it your OS credential store
supplies the cached credential that already works and you get a false pass.

Three outcomes, three different problems:

| Result | Meaning |
| --- | --- |
| lists branches | the token is fine — the problem is the server, the network, or the filesystem |
| `401` | the token value is wrong, revoked, or mangled in transit |
| `403` / `404` | the token is fine but the **account** can't read that project. GitLab returns 404, not 403, for projects you aren't a member of. A token never grants access the account doesn't have |

Had this been run first, the five hours would have been one.

---

## 3. Repair ownership before the first git command, not after the pull

On any box where something has ever been run as root:

```bash
sudo chown -R appuser:appuser /srv/app
sudo -u appuser git -C /srv/app status --short --branch   # prove git works locally
```

Only then try to fetch. A permission fault that happens *before* the network request
is indistinguishable from a network fault if you don't separate the two.

Related: [git-pull-refuses-after-chmod-file-mode.md](git-pull-refuses-after-chmod-file-mode.md).

---

## 4. `/root` is mode 700

Leaving a file in `/root` and then reading it as the service account:

```
fatal: '/root/update.bundle' does not appear to be a git repository
fatal: Could not read from remote repository.
Please make sure you have the correct access rights and the repository exists.
```

Nothing in that mentions permissions. The file is there and is a perfectly good
bundle; `appuser` simply cannot see into the directory. Move it:

```bash
sudo mv /root/update.bundle /tmp/ && sudo chmod 644 /tmp/update.bundle
```

---

## 5. SSH on 443, then a bundle, then this

In order of preference when the normal remote won't work:

1. **SSH over 443** — see
   [push-when-ssh-port-22-is-blocked.md](push-when-ssh-port-22-is-blocked.md). Useless
   if the SSH service is disabled by policy rather than merely firewalled.
2. **A git bundle.** `git bundle create update.bundle <base>..<branch>` produces one
   file that needs no credentials anywhere, and `git pull ./update.bundle <branch>`
   verifies every object against the repository before applying. Requires that you can
   get a file onto the box.
3. **The patch inside the command block** — below. For when you can't transfer a file
   either, only paste text.

---

## 6. Carrying the patch inside the command block

The situation: no git route, no SSH, no file transfer, and a mail gateway that rejects
any message whose body looks like shell commands. All you have is a person with root
who will paste what you send them.

```bash
git diff <base> <head> -- app/ config/ | gzip -9 | base64 -w 100
```

Restricting it to source directories is what makes this work — documentation and
fixtures are what make a diff large. 42 KB of diff became 11 KB of base64, which is
110 lines. That pastes into a terminal without complaint.

Wrap it so it reconstructs itself:

```bash
cd /tmp && cat > p.b64 <<'PATCH_EOF'
...110 lines of base64...
PATCH_EOF
base64 -d p.b64 | gunzip > p.patch
echo "--- want <sha256 you computed locally> ---"
sha256sum p.patch
sudo -u appuser git -C /srv/app apply --check p.patch && echo "OK TO APPLY" || echo "STOP"
sudo -u appuser git -C /srv/app apply p.patch
```

The base64 alphabet is `A-Za-z0-9+/=`, so no heredoc delimiter can collide with the
payload.

Three things make this safe rather than reckless:

- **A `sha256sum` printed next to its expected value.** A paste that lost or gained
  characters is caught before anything is written.
- **`git apply --check` first.** A dry run that touches nothing.
- **Test it before sending.** Apply it to a clean worktree of the exact commit the
  server is on and confirm the result matches the target:

```bash
git worktree add --detach /tmp/wt <base>
cd /tmp/wt && git apply --check /tmp/p.patch && git apply /tmp/p.patch
git add -A && git diff --cached --quiet <head> -- app/ config/ && echo "IDENTICAL"
```

### What it costs

`git apply` leaves the working tree correct and the history wrong — the server has the
new code while git still reports the old commit with uncommitted changes. **The next
`git pull` there will conflict.** Write down the cleanup at the same time you do it:

```bash
sudo -u appuser git -C /srv/app checkout -- app config
sudo -u appuser git -C /srv/app pull origin <branch>
```

---

## 7. "patch does not apply" often means "already applied"

A block pasted twice produces this, which looks like catastrophe:

```
error: app/Jobs/SomeJob.php: already exists in working directory
error: patch failed: app/Traits/SomeTrait.php:2
error: app/Traits/SomeTrait.php: patch does not apply
```

`already exists in working directory` for new files, plus `patch does not apply` for
modified ones, is exactly what git says about a patch that has **already succeeded**.
Check the resulting state before concluding anything.

---

## 8. End every block with verification that prints expected values

When someone else runs your commands and emails back a screenful of text, this is the
only part either of you can read:

```bash
echo "=== VERIFY: must print 1 5 5 1 3 ==="
grep -c "SomeJob::dispatch"  /srv/app/app/Traits/SomeTrait.php
grep -c "QueuedMailJob"      /srv/app/app/Http/Controllers/AuthController.php
...
```

In the run above, the wall of errors was followed by `1 5 5 1 3` — the expected
values. The deploy had succeeded on the first paste and the errors were the second
paste finding nothing to do. Without those counts it would have read as total failure
and been "fixed" into something worse.

Pick checks that prove the *behaviour* landed, not just that a file exists. One
measurement beats five greps:

```bash
sudo -u appuser php -r '...time the thing that was slow...'
```

---

## Gotchas

| Symptom | Cause |
| --- | --- |
| `REJECTED` / one-word failure from a script | stderr discarded; could be anything |
| `detected dubious ownership`, `.git/index: Permission denied` | something was run as root; `chown -R` and retry |
| `403` on fetch with a token that works elsewhere | the address is being refused, not the credential. Check with **no** credentials: `401` is normal, `403` means the IP is blocked |
| `does not appear to be a git repository` for a real bundle | the service account can't read the path — `/root` is 700 |
| `mv: cannot stat` at the top, everything after it "succeeds" | the file was never transferred; the rest ran on nothing |
| base64 payload fails `sha256sum` | the paste was reflowed — resend, don't apply |
| `git pull` conflicts after a hotfix | `git apply` was used; `git checkout -- <paths>` first |

---

## Testing a locked-down host's egress

Before blaming credentials, establish what the box can actually reach. A TCP connect
is not proof that the service answered:

```bash
timeout 10 bash -c 'exec 3<>/dev/tcp/gitlab.com/443' && echo "tcp ok"
curl -sS -o /dev/null -w '%{http_code}\n' https://gitlab.com/
curl -sS -i "https://gitlab.com/group/project.git/info/refs?service=git-upload-pack" | head -5
env | grep -i proxy; cat /etc/environment
```

On the box in question, outbound HTTP was filtered unevenly: one CDN downloaded fine
while an unrelated API hung for four seconds and returned nothing. That asymmetry is
worth knowing before you spend an hour on authentication.
