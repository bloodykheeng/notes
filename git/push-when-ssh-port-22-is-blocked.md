# Pushing when SSH port 22 is blocked (GitLab, GitHub)

Seen 1 Dec 2026 on a Kampala network: `git push` failed with `ssh: connect to host gitlab.com port 22: Network is
unreachable` while `https://gitlab.com` answered in the browser. Some networks (offices, hotels, some ISPs at some
hours) block port 22 only.

Push over SSH on port 443 with the same key, without changing the remote:

```bash
GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20" \
  git push ssh://git@altssh.gitlab.com:443/<group>/<repo>.git <branch>
# GitHub: ssh://git@ssh.github.com:443/<owner>/<repo>.git
```

- The commit is already made locally; only the push failed. `git status -sb` shows `[ahead 1]` until it lands.
- To use 443 for every call, add to `~/.ssh/config`:

  ```
  Host gitlab.com
    Hostname altssh.gitlab.com
    Port 443
  ```
- Check first that it is the port and not the network: `curl -sI https://gitlab.com` answers, `ssh -T git@gitlab.com`
  times out.
