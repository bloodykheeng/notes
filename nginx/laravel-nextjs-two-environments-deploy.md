# Deploy Laravel API + Next.js on one Ubuntu VPS, two environments (prod + test)

Copy-paste order for a fresh Ubuntu box hosting **two environments** of a Laravel API
(queue workers, scheduler, Reverb WebSockets) and a Next.js frontend (pm2), behind Nginx
with Let's Encrypt. Verified on Ubuntu 26.04 (Sep 2026).

Replace the domains and folders once at the top and keep them consistent everywhere:

| | Production | Test |
| --- | --- | --- |
| Frontend | `app.example.com` | `test.example.com` |
| API | `api.example.com` | `testapi.example.com` |
| Folder | `/var/www/<domain>` | `/var/www/<domain>` |
| Next.js port (pm2) | `3001` | `3000` |
| Reverb port (internal) | `8081` | `8080` |
| MySQL db / user | `myapp` / `myapp_user` | `myapp_test` / `myapp_test_user` |
| PHP-FPM socket | `/run/php/php8.4-fpm.sock` | same |

Rules that avoid every problem met so far:

- Everything Laravel runs as **`www-data`**: PHP-FPM, queue workers, Reverb, the cron scheduler.
  Root-created cache folders break `www-data` later (see
  [laravel-production-cache-permission-error-fix.md](laravel-production-cache-permission-error-fix.md)).
- Each environment gets its **own** MySQL user scoped to its own database, its own Reverb
  app id/key/secret, its own Reverb port, its own Next.js port.
- Install the PHP version the project was **developed on**, not whatever the OS ships.

---

## 1. DNS

`A` records for all four hosts (plus `www.` variants) pointing at the VPS IP. Verify from
your machine before touching the server:

```bash
nslookup api.example.com 8.8.8.8
```

---

## 2. Server packages

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y nginx mysql-server supervisor certbot python3-certbot-nginx git unzip curl ufw
sudo ufw allow OpenSSH
sudo ufw allow 'Nginx Full'
sudo ufw enable
```

### PHP 8.4 (the version the project uses)

Ubuntu 22.04 / 24.04:

```bash
sudo add-apt-repository ppa:ondrej/php -y
sudo apt update
```

Ubuntu 26.04 and newer (the PPA is retired, use packages.sury.org):

```bash
sudo apt install -y lsb-release ca-certificates apt-transport-https
sudo curl -sSLo /tmp/debsuryorg-archive-keyring.deb https://packages.sury.org/debsuryorg-archive-keyring.deb
sudo dpkg -i /tmp/debsuryorg-archive-keyring.deb
sudo sh -c 'echo "deb [signed-by=/usr/share/keyrings/deb.sury.org-php.gpg] https://packages.sury.org/php/ $(lsb_release -sc) main" > /etc/apt/sources.list.d/php.list'
sudo apt update
```

Then:

```bash
sudo apt install -y php8.4-fpm php8.4-cli php8.4-mbstring php8.4-xml php8.4-bcmath \
  php8.4-curl php8.4-gd php8.4-zip php8.4-mysql php8.4-intl
sudo update-alternatives --set php /usr/bin/php8.4
php -v
```

If the OS shipped a different PHP (26.04 ships 8.5), stop its FPM so nothing picks it up:

```bash
sudo systemctl disable --now php8.5-fpm
```

### Composer

```bash
curl -sS https://getcomposer.org/installer | php && sudo mv composer.phar /usr/local/bin/composer
```

### Node via nvm, then pm2

```bash
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
exec $SHELL
nvm install --lts
nvm alias default node
node -v && npm -v
npm install -g pm2
```

nvm installs Node for the user running the commands; run `pm2 startup` later as that same
user so the generated service points at nvm's Node.

---

## 3. Git access (deploy key)

```bash
ssh-keygen -t ed25519 -C "deploy server" -f ~/.ssh/id_ed25519 -N ""
cat ~/.ssh/id_ed25519.pub
```

Paste the public key in GitLab: Project > Settings > Repository > Deploy keys (read-only) for
**each** repository. Then:

```bash
ssh -T git@gitlab.com
```

---

## 4. Clone (four folders)

```bash
cd /var/www
git clone -b <branch> git@gitlab.com:<group>/<api-repo>.git   api.example.com
git clone -b <branch> git@gitlab.com:<group>/<api-repo>.git   testapi.example.com
git clone -b <branch> git@gitlab.com:<group>/<frontend-repo>.git  app.example.com
git clone -b <branch> git@gitlab.com:<group>/<frontend-repo>.git  test.example.com
```

---

## 5. MySQL: one database + one user per environment

```bash
sudo mysql
```

```sql
CREATE DATABASE myapp      CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE myapp_test CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE USER 'myapp_user'@'localhost'      IDENTIFIED BY 'PROD_PASSWORD';
CREATE USER 'myapp_test_user'@'localhost' IDENTIFIED BY 'TEST_PASSWORD';

GRANT ALL PRIVILEGES ON myapp.*      TO 'myapp_user'@'localhost';
GRANT ALL PRIVILEGES ON myapp_test.* TO 'myapp_test_user'@'localhost';
FLUSH PRIVILEGES;
EXIT;
```

Never point the app at `root`: Ubuntu's MySQL root uses `auth_socket`, so Laravel gets
`SQLSTATE[HY000] [1698] Access denied for user 'root'@'localhost'`.

---

## 6. Laravel: env, generated values, install

Do this once per API folder (`api.example.com` with prod values, `testapi.example.com` with test values).

```bash
cd /var/www/testapi.example.com
cp .env.example .env
nano .env
```

Values to set. Mail, Firebase, Google sign-in and reCAPTCHA values: see
[../integrations/google-workspace-mail-firebase-oauth-recaptcha.md](../integrations/google-workspace-mail-firebase-oauth-recaptcha.md).

```env
APP_ENV=production
APP_DEBUG=false
APP_URL=https://testapi.example.com
FRONTEND_URL=https://test.example.com

DB_DATABASE=myapp_test
DB_USERNAME=myapp_test_user
DB_PASSWORD=TEST_PASSWORD

QUEUE_CONNECTION=database
BROADCAST_CONNECTION=reverb
```

Reverb: generate a fresh id/key/secret **per environment** (do not reuse dev values):

```bash
echo "REVERB_APP_ID=$(shuf -i 100000-999999 -n 1)"
echo "REVERB_APP_KEY=$(openssl rand -hex 10)"
echo "REVERB_APP_SECRET=$(openssl rand -hex 10)"
```

```env
REVERB_APP_ID=<generated>
REVERB_APP_KEY=<generated>
REVERB_APP_SECRET=<generated>
REVERB_HOST="testapi.example.com"   # public: what browsers connect to
REVERB_PORT=443
REVERB_SCHEME=https
REVERB_SERVER_HOST=0.0.0.0                        # internal: where the process listens
REVERB_SERVER_PORT=8080                           # prod uses 8081
```

Install:

```bash
composer install --no-dev --optimize-autoloader
sudo -u www-data php artisan key:generate
sudo -u www-data php artisan storage:link
sudo -u www-data php artisan migrate --force
sudo -u www-data php artisan optimize        # config + events + routes + views
```

Run artisan as **`www-data`**, never as root. Laravel's docs require only that "the web server
process owner has permission to write to `bootstrap/cache` and `storage`", but whoever runs a
command **creates** files there: root creates them `root:root 644` and the web user silently
loses write access. The failure surfaces much later as a bare 500 with an empty body and an
empty log (see the troubleshooting table).

Ownership (once, and again after any root-run command touched these folders):

```bash
sudo chown -R www-data:www-data /var/www/testapi.example.com/storage \
  /var/www/testapi.example.com/bootstrap/cache
sudo find /var/www/testapi.example.com/storage /var/www/testapi.example.com/bootstrap/cache \
  -type d -exec chmod 775 {} \;
sudo find /var/www/testapi.example.com/storage /var/www/testapi.example.com/bootstrap/cache \
  -type f -exec chmod 664 {} \;
cd /var/www/testapi.example.com && git config core.fileMode false
```

Folders 775 and files 664, never `chmod -R 775`: that puts the executable bit on every file,
git tracks the bit, and the next pull that touches a fixture in `storage` refuses with "Your
local changes would be overwritten". `core.fileMode false` makes the clone ignore permission
bits for good. See [../git/git-pull-refuses-after-chmod-file-mode.md](../git/git-pull-refuses-after-chmod-file-mode.md).

> Two rules that come with `config:cache`:
>
> - It is safe only if no app code calls `env()` directly (it returns `null` once config is
>   cached). Check with `grep -rn "env('" app routes`; move any hits into a `config/*.php` file.
> - Re-run it after **every** `.env` edit, and make it the last step of the deploy. A value
>   added afterwards is invisible to the app: `php artisan config:show <key>` prints what the
>   app actually loaded, which is the fastest way to catch a stale cache.

---

## 7. Next.js: env, build, pm2

Next.js reads **`.env.production`** at `npm run build` on every server, so on the test
server that file holds the **test** values. Do this per frontend folder. Firebase / Google
sign-in / reCAPTCHA keys and the service-worker pattern: see
[../nextjs/firebase-messaging-sw-and-nextauth-google.md](../nextjs/firebase-messaging-sw-and-nextauth-google.md).

```bash
cd /var/www/test.example.com
nano .env.production
```

```env
NEXT_PUBLIC_BASE_URL=https://testapi.example.com
NEXT_PUBLIC_API_BASE_URL=https://testapi.example.com/api
NEXTAUTH_URL=https://test.example.com
NEXTAUTH_SECRET=<npx auth secret>

# Only the key: the browser needs key, host, port and scheme. NEVER the app id or secret here:
# every NEXT_PUBLIC_ value is compiled into the JavaScript each visitor downloads.
NEXT_PUBLIC_REVERB_APP_KEY=<same as the API .env>
NEXT_PUBLIC_REVERB_HOST="testapi.example.com"
NEXT_PUBLIC_REVERB_PORT=443
NEXT_PUBLIC_REVERB_SCHEME=https
```

The API also needs the Google client id (same value as the Next.js one, no secret) if sign-in with Google is on:
`GOOGLE_CLIENT_ID=` in the API `.env` (`nextjs/firebase-messaging-sw-and-nextauth-google.md` section 2).
`NEXTAUTH_URL` is this site's own frontend host; the API host there gives Google `redirect_uri_mismatch`.

```bash
npm ci
npm run build
pm2 start npm --name app_test -- start                 # port 3000
```

Prod, on a different port:

```bash
cd /var/www/app.example.com
npm ci && npm run build
pm2 start npm --name app_prod -- start -- --port=3001  # port 3001
```

Survive reboots:

```bash
pm2 save
pm2 startup   # run the command it prints
```

Rotate pm2's own logs (`~/.pm2/logs`), which nothing rotates by default. A plain `logrotate` rule, not
`pm2 install pm2-logrotate` (no extra pm2 process, no npm download on the server):

```bash
cat > /etc/logrotate.d/pm2-root <<'EOF'
/root/.pm2/logs/*.log {
    weekly
    maxsize 20M
    rotate 8
    missingok
    notifempty
    compress
    delaycompress
    copytruncate
}
EOF
logrotate -d /etc/logrotate.d/pm2-root 2>&1 | grep -iE "error|rotating pattern"   # a pattern line, no error
```

---

## 8. Nginx

### API server block (per environment)

`sudo nano /etc/nginx/sites-available/testapi.example.com`

```nginx
server {
    server_name testapi.example.com www.testapi.example.com;

    root /var/www/testapi.example.com/public;
    index index.php index.html;
    client_max_body_size 50M;

    location / {
        try_files $uri $uri/ /index.php?$query_string;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php8.4-fpm.sock;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        include fastcgi_params;
        fastcgi_hide_header X-Powered-By;
    }

    location ~ /\.(?!well-known).* {
        deny all;
    }

    # Reverb WebSocket: only /app and /apps go to the Reverb process.
    # proxy_pass port = this environment's REVERB_SERVER_PORT (prod 8081).
    location ~ ^/(app|apps) {
        proxy_http_version 1.1;
        proxy_set_header Host $http_host;
        proxy_set_header Scheme $scheme;
        proxy_set_header SERVER_PORT $server_port;
        proxy_set_header REMOTE_ADDR $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "Upgrade";
        proxy_pass http://127.0.0.1:8080;
    }
}
```

### Frontend server block (per environment)

`sudo nano /etc/nginx/sites-available/test.example.com`

```nginx
server {
    server_name test.example.com www.test.example.com;

    gzip on;
    gzip_proxied any;
    gzip_types application/javascript application/x-javascript text/css text/javascript;
    gzip_comp_level 5;
    gzip_buffers 16 8k;
    gzip_min_length 256;

    location /_next/static/ {
        alias /var/www/test.example.com/.next/static/;
        expires 365d;
        access_log off;
    }

    # proxy_pass port = this environment's pm2 port (prod 3001)
    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_cache_bypass $http_upgrade;
    }
}
```

Enable all four and reload:

```bash
sudo ln -s /etc/nginx/sites-available/api.example.com     /etc/nginx/sites-enabled/
sudo ln -s /etc/nginx/sites-available/testapi.example.com /etc/nginx/sites-enabled/
sudo ln -s /etc/nginx/sites-available/app.example.com        /etc/nginx/sites-enabled/
sudo ln -s /etc/nginx/sites-available/test.example.com    /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
```

---

## 9. SSL (one command, all hosts)

```bash
sudo certbot --nginx \
  -d app.example.com -d www.app.example.com \
  -d api.example.com -d www.api.example.com \
  -d test.example.com -d www.test.example.com \
  -d testapi.example.com -d www.testapi.example.com
```

Certbot edits the server blocks (443 + redirect). Renewal is automatic:
`sudo systemctl status certbot.timer`.

---

## 10. Supervisor: queue workers + Reverb (one file per process)

`sudo nano /etc/supervisor/conf.d/testapi.example.com-worker.conf`

```ini
[program:testapi.example.com-worker]
process_name=%(program_name)s_%(process_num)02d
command=php /var/www/testapi.example.com/artisan queue:work database --sleep=3 --tries=3 --max-time=3600
autostart=true
autorestart=true
user=www-data
numprocs=8
redirect_stderr=true
stdout_logfile=/var/www/testapi.example.com/storage/logs/worker.log
; Supervisor rotates this file itself; without these it keeps 50 MB x 10 per program.
stdout_logfile_maxbytes=10MB
stdout_logfile_backups=5
stopwaitsecs=3600
```

`sudo nano /etc/supervisor/conf.d/testapi.example.com-reverb.conf`

```ini
[program:testapi.example.com-reverb]
process_name=%(program_name)s_%(process_num)02d
command=php /var/www/testapi.example.com/artisan reverb:start --host=0.0.0.0 --port=8080
autostart=true
autorestart=true
user=www-data
numprocs=1
redirect_stderr=true
stdout_logfile=/var/www/testapi.example.com/storage/logs/reverb.log
stdout_logfile_maxbytes=10MB
stdout_logfile_backups=5
; Reverb has no job to finish, so it stops fast. A worker's 3600 here once hung a whole
; supervisorctl restart for over ten minutes (security/php-node-security-patch.md 2.3).
stopwaitsecs=10
```

Same two files for `api.example.com` with `--port=8081`. Then:

```bash
sudo supervisorctl reread
sudo supervisorctl update
sudo supervisorctl status
```

Manage:

```bash
sudo supervisorctl restart all
sudo supervisorctl restart testapi.example.com-worker:*
sudo supervisorctl restart api.example.com-reverb:*
```

---

## 11. Scheduler (cron as www-data, never root)

```bash
sudo crontab -u www-data -e
```

```cron
* * * * * cd /var/www/api.example.com && php artisan schedule:run >> /dev/null 2>&1
* * * * * cd /var/www/testapi.example.com && php artisan schedule:run >> /dev/null 2>&1
```

Make sure the same lines are **not** in `crontab -e` (root) or `sudo crontab -e`.

---

## 12. Verify

```bash
sudo supervisorctl status                       # all RUNNING
pm2 status                                      # app_prod + app_test online
sudo ss -ltnp | grep -E ':(3000|3001|8080|8081)' # four listeners
curl -I https://testapi.example.com/api/v1/health 2>/dev/null | head -1
```

Browser: open the frontend, log in, DevTools > Network > WS shows
`wss://testapi.example.com/app/<key>` with status 101.

---

## 13. Redeploy (every code change)

API:

```bash
cd /var/www/testapi.example.com
git pull
composer install --no-dev --optimize-autoloader
sudo -u www-data php artisan migrate --force
sudo -u www-data php artisan optimize
sudo chown -R www-data:www-data storage bootstrap/cache   # belt and braces
sudo supervisorctl restart testapi.example.com-worker:* testapi.example.com-reverb:*
```

The worker restart is not optional: a queue worker keeps the old code in memory until
restarted, which is the most common "my change is not working" on this stack.

If `git pull` refuses with "Your local changes would be overwritten", do not stash or reset
yet. Run `git diff --stat`: if every file shows `old mode 100644 / new mode 100755` and no
content change, a `chmod -R` caused it and `git config core.fileMode false` fixes it. Anything
with real content lines is somebody's edit. See
[../git/git-pull-refuses-after-chmod-file-mode.md](../git/git-pull-refuses-after-chmod-file-mode.md).

Frontend:

```bash
cd /var/www/test.example.com
git pull
npm ci && npm run build
pm2 restart app_test
```

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `composer install`: `requires php ... your php version (8.5.x) does not satisfy` | OS PHP is newer than the lock file. Install the project's PHP version (section 2), `update-alternatives --set php`. Do not `composer update`. |
| `SQLSTATE[HY000] [1698] Access denied for user 'root'` | App is using MySQL root (auth_socket). Use the per-environment user (section 5). |
| `file_put_contents(.../storage/framework/cache...): Failed to open stream` | Something ran as root. Move cron to `www-data`, re-run the chown/chmod (section 6). |
| Bare **500, empty body, nothing in `laravel.log`** (newest entry days old) | `laravel.log` is root-owned, so Laravel fails while logging the exception. `ls -la storage/logs/` then `chown -R www-data storage bootstrap/cache`. |
| `git pull`: `Your local changes to the following files would be overwritten` on files nobody edited | Permission bits from a `chmod -R`. `git diff --stat` shows `old mode 100644 / new mode 100755` and no content; `git config core.fileMode false`, then pull. [../git/git-pull-refuses-after-chmod-file-mode.md](../git/git-pull-refuses-after-chmod-file-mode.md) |
| A value you just put in `.env` has no effect | Config cache built before the edit. `php artisan config:show <key>`, then `config:clear && config:cache`, then restart the Supervisor programs. |
| Supervisor `FATAL Exited too quickly` on the second Reverb | Both environments on the same `--port`. `grep -H command= /etc/supervisor/conf.d/*reverb*.conf`. |
| Realtime events never arrive | Worker not running or stale (`supervisorctl restart ...-worker:*`), or `BROADCAST_CONNECTION` not `reverb`. |
| Browser `WebSocket connection failed` | Nginx `/app` block missing the `Upgrade` headers, or `proxy_pass` port is the other environment's. |
| Push notifications silently stop after deploy | App code reads `env()` directly and `config:cache` is on. Move the values into `config/`. |
| Next.js shows the wrong API | `.env.production` on that server has the other environment's values; fix and `npm run build` again. |
| `npm run build` stops at an **"Upgrade now / Skip"** menu, and after "Upgrade now" the site is down (pm2 crash loop, `Could not find a production build`) | Next.js 16.4+ with `experimental.agentUpgrade` asks in a terminal. "Upgrade now" kills the build halfway and **exits 0**, so `&& pm2 restart` starts a broken `.next`. Fix: `env CI=1 npm run build && pm2 restart app_test` (CI hides the menu). On a server always pick Skip or build with `env CI=1`; upgrade locally, test, commit, deploy (Alpha, 3 Dec 2026). |
