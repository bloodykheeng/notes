#!/usr/bin/env bash
# =====================================================================
#  CFP BOX CHECKUP -- one script, three jobs, in this order:
#
#    A. PATCH + BREAK-IN AUDIT   read-only, changes nothing
#    B. MAIL TEST                sends exactly one test message
#    C. WRAPPER REPAIR           rewrites the oag-* helper scripts
#
#  A runs first because the break-in check must happen before anything
#  on disk is touched. C runs last because it is the only part that
#  modifies files, so a problem there cannot cost you the mail answer.
#
#  Nothing here restarts nginx, PHP-FPM, supervisor or pm2.
#
#  Patching itself is NOT done here -- follow
#  security/php-node-security-patch.md (sections 2.3 and 2.4) in the
#  coding-notes repo. It carries the Alpha (3 Nov 2026) and PPDA
#  (7 Dec 2026) lessons, including the pm2 trap that took both PPDA
#  sites down for ten minutes.
#
#  Run:  sudo bash /root/cfp-checkup.sh you@example.com
# =====================================================================

set -uo pipefail

TO="${1:-}"
if [ -z "$TO" ]; then
    echo "usage: sudo bash cfp-checkup.sh <recipient@address>"
    echo "       the address receives one test message in section B"
    exit 1
fi

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- PATCH AND BREAK-IN AUDIT (read-only)"

# --- PHP thresholds (verify at https://www.php.net/ChangeLog-8.php) -----
# PHP2Shell CVE-2026-109618 / CVE-2026-109619: unauthenticated RCE,
#   CVSS 9.2, listed in CISA KEV (exploited in the wild).
#   Fixed in 8.2.35 / 8.3.36 / 8.4.27 / 8.5.12
# phpAfterShell CVE-2026-126714: session-handling flaw, file-backed sessions.
#   Reported fixed in 8.2.36 / 8.3.37 / 8.4.28 / 8.5.13
PHP2SHELL_82=8.2.35; PHP2SHELL_83=8.3.36; PHP2SHELL_84=8.4.27
AFTERSHELL_82=8.2.36; AFTERSHELL_83=8.3.37; AFTERSHELL_84=8.4.28

hr() { printf '%s\n' "----------------------------------------------------------"; }

echo "=========================================================="
echo " CFP PATCH AUDIT   $(date '+%F %T')   $(hostname)"
echo "=========================================================="

echo
echo "================ OS ================"
. /etc/os-release 2>/dev/null
echo "  $PRETTY_NAME"
echo "  kernel: $(uname -r)"
if [ -f /var/run/reboot-required ]; then
    echo "  REBOOT REQUIRED (a patched kernel/library is installed but not live)"
    cat /var/run/reboot-required.pkgs 2>/dev/null | sed 's/^/    /'
else
    echo "  no reboot pending"
fi

check_php() {
    local bin="$1" label="$2"
    command -v "$bin" >/dev/null 2>&1 || return 0
    local v series t1 t2
    v=$("$bin" -r 'echo PHP_VERSION;' 2>/dev/null)
    [ -z "$v" ] && return 0
    series=$(echo "$v" | cut -d. -f1,2)
    case "$series" in
        8.2) t1=$PHP2SHELL_82; t2=$AFTERSHELL_82 ;;
        8.3) t1=$PHP2SHELL_83; t2=$AFTERSHELL_83 ;;
        8.4) t1=$PHP2SHELL_84; t2=$AFTERSHELL_84 ;;
        *)   t1=""; t2="" ;;
    esac
    hr
    printf '  %-12s %s\n' "$label" "$v"
    if [ -z "$t1" ]; then
        echo "    series $series not in the threshold table -- check php.net manually"
        return 0
    fi
    if dpkg --compare-versions "$v" ge "$t1"; then
        echo "    PHP2Shell (RCE, exploited in wild) : PATCHED  (>= $t1)"
    else
        echo "    PHP2Shell (RCE, exploited in wild) : *** VULNERABLE *** needs >= $t1"
    fi
    if dpkg --compare-versions "$v" ge "$t2"; then
        echo "    phpAfterShell (sessions)           : PATCHED  (>= $t2)"
    else
        echo "    phpAfterShell (sessions)           : BEHIND -- needs >= $t2"
    fi
}

echo
echo "================ PHP ================"
echo "  NOTE: Debian/Ubuntu sometimes backport fixes without bumping the"
echo "  upstream version, so a 'VULNERABLE' line can be a false alarm."
echo "  The package changelog below is the authority."
check_php php      "php (cli)"
check_php php8.2   "php8.2"
check_php php8.3   "php8.3"
check_php php8.4   "php8.4"
hr

echo
echo "  --- which FPM socket does the API actually use? ---"
grep -rhRoE 'fastcgi_pass[[:space:]]+unix:[^;]+' /etc/nginx/sites-enabled/ 2>/dev/null | sort -u | sed 's/^/    /'
echo "    (that is the version that matters most -- it runs the app)"

echo
echo "  --- installed php packages ---"
dpkg -l | awk '/^ii.*php/ {printf "    %-34s %s\n", $2, $3}' | head -40

echo
echo "  --- package origin (PPA vs distro) ---"
apt-cache policy php8.2-fpm php8.3-fpm 2>/dev/null | grep -E '^\S|500 http' | head -20 | sed 's/^/    /'

echo
echo "  --- security changelog for the running FPM package ---"
for p in php8.2-fpm php8.3-fpm; do
    dpkg -l "$p" >/dev/null 2>&1 || continue
    echo "    $p:"
    zcat -f "/usr/share/doc/$p/changelog.Debian.gz" 2>/dev/null | head -12 | sed 's/^/      /' \
        || echo "      changelog unavailable"
done

echo
echo "  !!! PHP 8.2 REACHES END OF LIFE ON 31 DECEMBER 2026 !!!"
echo "  After that date it receives no security fixes at all. php8.3 is"
echo "  already installed on this box and the app requires only ^8.2, so"
echo "  moving the fastcgi_pass socket to php8.3-fpm is the plan."

echo
echo "================ NODE / NPM ================"
if command -v node >/dev/null 2>&1; then
    NV=$(node -v | tr -d 'v')
    NMAJ=$(echo "$NV" | cut -d. -f1)
    echo "  node: v$NV   ($(command -v node))"
    echo "  npm:  $(npm -v 2>/dev/null || echo 'not found')"
    case "$NMAJ" in
        20) echo "  *** Node 20.x went END OF LIFE on 2026-04-30 -- no security fixes. UPGRADE. ***" ;;
        22|24|26) echo "  Node $NMAJ.x is an active release line." ;;
        *)  echo "  Node $NMAJ.x -- check support status at nodejs.org/en/about/previous-releases" ;;
    esac
    echo
    echo "  Node shipped a security release for 22.x / 24.x / 26.x on"
    echo "  2026-12-09, highest severity HIGH. Compare the version above"
    echo "  against nodejs.org/en/blog/vulnerability/december-2026-security-releases"
    echo "  apt source: $(apt-cache policy nodejs 2>/dev/null | grep -m1 '500 http' | awk '{print $2}')"
else
    echo "  node not on root's PATH -- it may be installed per-user or via nvm."
    echo "  try:  sudo -u cfpwebapp bash -lc 'node -v'"
fi

echo
echo "================ OTHER EXPOSED SERVICES ================"
printf '  %-10s %s\n' "nginx"   "$(nginx -v 2>&1 | sed 's/.*nginx\///')"
printf '  %-10s %s\n' "openssl" "$(openssl version 2>/dev/null)"
printf '  %-10s %s\n' "mysql"   "$(mysql --version 2>/dev/null | sed 's/.*Distrib //;s/,.*//')"
printf '  %-10s %s\n' "openssh" "$(sshd -V 2>&1 | head -1)"

echo
echo "================ PENDING SECURITY UPDATES ================"
echo "  (this runs apt update, which only refreshes the package index)"
apt-get update -qq 2>/dev/null
UPG=$(apt list --upgradable 2>/dev/null | grep -v '^Listing')
if [ -z "$UPG" ]; then
    echo "  nothing to upgrade -- fully patched against configured repos"
else
    echo "$UPG" | sed 's/^/  /'
    echo
    echo "  --- of those, security updates ---"
    echo "$UPG" | grep -iE 'security' | sed 's/^/  /' || echo "  none flagged security"
fi

echo
echo "  --- Ubuntu Pro security status (if available) ---"
if command -v pro >/dev/null 2>&1; then
    pro security-status 2>/dev/null | head -25 | sed 's/^/  /'
else
    echo "  'pro' not installed"
fi

echo
echo "  --- unattended-upgrades ---"
echo "  service: $(systemctl is-active unattended-upgrades 2>/dev/null || echo 'not-found')"
grep -rhs 'Unattended-Upgrade\|APT::Periodic' /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null | sed 's/^/  /' \
    || echo "  20auto-upgrades not configured -- automatic security patching is OFF"

echo "================ BREAK-IN CHECK ================"
echo "  PHP2Shell is exploited in the wild and needs no login, so if this"
echo "  box ran an unpatched PHP after 2026-10-19 it was reachable."
echo "  Run this BEFORE any git pull -- a pull rewrites file dates and"
echo "  hides exactly what this looks for."
SINCE=2026-10-19
APPS="/var/www/oagapi"
WEBS=$(find /var/www -maxdepth 1 -mindepth 1 -type d ! -name oagapi 2>/dev/null | tr '\n' ' ')
echo "  api:   $APPS"
echo "  front: $WEBS"

echo
echo "  --- PHP changed since $SINCE (outside vendor and caches) ---"
for d in $APPS; do
    find "$d" -name '*.php' -newermt "$SINCE" \
        -not -path '*/vendor/*' -not -path '*/storage/framework/*' 2>/dev/null
done | head -40 | sed 's/^/    /'
echo "    (your own deploys appear here -- fine ONLY if git status below is clean)"

echo
echo "  --- PHP where uploads and public files live (should be NOTHING) ---"
for d in $APPS; do
    find "$d/storage/app" "$d/public" -name '*.ph*' ! -path '*/public/index.php' 2>/dev/null
done | head -20 | sed 's/^/    /'

echo
echo "  --- files edited or added outside git (should be NOTHING) ---"
for d in $APPS $WEBS; do
    [ -d "$d/.git" ] || continue
    echo "    -- $d"
    git -c safe.directory="$d" -C "$d" status --short --untracked-files=all 2>/dev/null | head -12 | sed 's/^/      /'
done

echo
echo "  --- crontabs ---"
crontab -l 2>/dev/null | sed 's/^/    /' || echo "    (none for root)"
for u in www-data oagapi cfpwebapp; do
    id "$u" >/dev/null 2>&1 || continue
    echo "    -- $u"
    crontab -u "$u" -l 2>/dev/null | sed 's/^/      /' || echo "      (none)"
done
ls -la /etc/cron.d 2>/dev/null | sed 's/^/    /'

echo
echo "  --- www-data processes that are not php-fpm/artisan/nginx ---"
ps -u www-data -o pid,etime,cmd 2>/dev/null | grep -vE 'php-fpm|artisan|nginx|grep|CMD' | sed 's/^/    /' || echo "    none"

echo
echo "  --- listening ports ---"
ss -ltnp 2>/dev/null | sed 's/^/    /'

echo
echo "  --- SSH logins since $SINCE ---"
journalctl -u ssh -u sshd --since "$SINCE" --no-pager 2>/dev/null \
    | grep Accepted | awk '{print $1,$2,$3,$9,$11}' | tail -15 | sed 's/^/    /' \
    || echo "    (journal unavailable)"
echo "  --- failed password attempts since $SINCE ---"
echo -n "    count: "
journalctl -u ssh -u sshd --since "$SINCE" --no-pager 2>/dev/null | grep -c 'Failed password'

echo
echo "  --- firewall ---"
ufw status 2>/dev/null | head -12 | sed 's/^/    /'

echo
echo "  --- fail2ban ---"
fail2ban-client status 2>/dev/null | sed 's/^/    /' || echo "    fail2ban-client unavailable"

echo
echo "=========================================================="
echo " END OF AUDIT -- nothing was changed."
echo
echo " Next: patch using security/php-node-security-patch.md sections 2.3"
echo " (PHP) and 2.4 (Node) in the coding-notes repo. Do NOT run"
echo " 'pm2 update' from a script -- that is what took both PPDA sites"
echo " down for ten minutes on 7 Dec 2026."
echo "=========================================================="

banner "SECTION B -- MAIL TEST (sends one message)"

APP=/var/www/oagapi

[ -d "$APP" ] || { echo "ABORT: $APP not found"; exit 1; }

# Run as whoever owns the logs, NEVER as root -- root-owned files under
# storage/ are what broke the app after the August deploy.
OWNER=$(stat -c %U "$APP/storage/logs" 2>/dev/null || stat -c %U "$APP")
echo "running as: $OWNER"

TMP=$(mktemp -d /tmp/cfp-mailprobe.XXXXXX)
chmod 0711 "$TMP"
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

cat > "$TMP/probe.php" <<'PHPPROBE'
<?php
// Bootstrap Laravel without the console kernel's interactive baggage.
$app = require '/var/www/oagapi/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

$mode = $argv[1] ?? 'config';

if ($mode === 'config') {
    $m = config('mail.default');
    $show = function ($label, $v) {
        if ($v === null)      { $v = 'NULL  <-- MISSING'; }
        elseif ($v === '')    { $v = "''    <-- EMPTY"; }
        else                  { $v = (string) $v; }
        printf("  %-14s %s\n", $label, $v);
    };
    $show('mailer',       $m);
    $show('host',         config("mail.mailers.$m.host"));
    $show('port',         config("mail.mailers.$m.port"));
    $show('encryption',   config("mail.mailers.$m.encryption") ?: config("mail.mailers.$m.scheme"));
    $show('username',     config("mail.mailers.$m.username"));
    printf("  %-14s %s\n", 'password', config("mail.mailers.$m.password") ? 'SET' : 'NOT SET  <-- PROBLEM');
    $show('from address', config('mail.from.address'));
    $show('from name',    config('mail.from.name'));
    $show('frontend_url', config('app.frontend_url'));
    $show('app url',      config('app.url'));
    $show('queue driver', config('queue.default'));
    // machine-readable for the shell to pick up
    printf("PROBE_HOST=%s\n", config("mail.mailers.$m.host") ?? '');
    printf("PROBE_PORT=%s\n", config("mail.mailers.$m.port") ?? '');
    exit(0);
}

if ($mode === 'lastfail') {
    try {
        $row = Illuminate\Support\Facades\DB::table('failed_jobs')
            ->orderByDesc('failed_at')->first();
        if (!$row) { echo "  no failed jobs\n"; exit(0); }
        echo "  most recent failure: {$row->failed_at}\n";
        $lines = explode("\n", (string) $row->exception);
        foreach (array_slice($lines, 0, 6) as $l) {
            echo '  ' . substr($l, 0, 200) . "\n";
        }
    } catch (\Throwable $e) {
        echo '  could not read failed_jobs: ' . $e->getMessage() . "\n";
    }
    exit(0);
}

if ($mode === 'send') {
    $to = $argv[2] ?? '';
    if ($to === '') { echo "  no recipient\n"; exit(1); }
    try {
        Illuminate\Support\Facades\Mail::raw(
            'CFP mail test sent ' . now()->toDateTimeString()
                . ' from ' . gethostname()
                . '. If you received this, outbound mail from the API works.',
            function ($msg) use ($to) {
                $msg->to($to)->subject('CFP mail test ' . now()->format('H:i:s'));
            }
        );
        echo "  RESULT: accepted by the mail transport (no exception thrown)\n";
    } catch (\Throwable $e) {
        echo "  RESULT: FAILED\n";
        echo '  ' . get_class($e) . "\n";
        foreach (explode("\n", $e->getMessage()) as $l) {
            echo '  ' . substr($l, 0, 220) . "\n";
        }
    }
    exit(0);
}

echo "unknown mode\n";
exit(1);
PHPPROBE

chown "$OWNER" "$TMP/probe.php"
RUN="sudo -u $OWNER env HOME=$TMP php"

echo
echo "================ 1. MAIL CONFIG (as the app actually sees it) ================"
OUT=$($RUN "$TMP/probe.php" config 2>&1)
echo "$OUT" | grep -v '^PROBE_'
echo
echo "  NULL/EMPTY above = the value is missing from config/. Under a cached"
echo "  config, env() returns null, so mail is built with no host and fails"
echo "  silently. frontend_url NULL = every email button renders href=\"\"."

HOST=$(echo "$OUT" | sed -n 's/^PROBE_HOST=//p' | tr -d '\r')
PORT=$(echo "$OUT" | sed -n 's/^PROBE_PORT=//p' | tr -d '\r')

echo
echo "================ 2. CONFIG CACHE STATE ================"
if [ -f "$APP/bootstrap/cache/config.php" ]; then
    echo "  config IS cached ($(stat -c %y "$APP/bootstrap/cache/config.php" | cut -d. -f1))"
    echo "  -> .env edits have NO effect until the config cache is rebuilt"
else
    echo "  config is NOT cached (reading .env live)"
fi

echo
echo "================ 3. CAN WE REACH THE SMTP SERVER? ================"
if [ -n "$HOST" ] && [ -n "$PORT" ]; then
    echo "  target: $HOST:$PORT"
    if getent hosts "$HOST" >/dev/null 2>&1; then
        echo "  DNS:         resolves to $(getent hosts "$HOST" | awk '{print $1}' | head -1)"
    else
        echo "  DNS:         DOES NOT RESOLVE  <-- fix the hostname first"
    fi
    if timeout 10 bash -c "exec 3<>/dev/tcp/$HOST/$PORT" 2>/dev/null; then
        echo "  TCP connect: OK"
    else
        echo "  TCP connect: FAILED -- firewall, or wrong host/port."
        echo "               Outbound 25/465/587 is commonly blocked here;"
        echo "               inbound 80 already is (that broke certbot in Aug)."
    fi
else
    echo "  SKIPPED: host/port not set in config (see step 1)"
fi

echo
echo "================ 4. QUEUE WORKERS ================"
echo "  supervisor: $(systemctl is-active supervisor 2>/dev/null || echo not-found)"
supervisorctl status 2>/dev/null | sed 's/^/  /' || echo "  supervisorctl unavailable"
echo
echo "  --- why the most recent queued mail died ---"
$RUN "$TMP/probe.php" lastfail 2>&1

echo
echo "================ 5. RECENT MAIL ERRORS IN LOG ================"
if [ -r "$APP/storage/logs/laravel.log" ]; then
    grep -aiE 'mailer|smtp|Failed to authenticate|Connection could not be established|symfony.*Mailer' \
        "$APP/storage/logs/laravel.log" 2>/dev/null | tail -12 | cut -c1-220 || echo "  none found"
else
    echo "  laravel.log not readable"
fi

echo
echo "================ 6. SEND A REAL TEST MESSAGE ================"
echo "  to: $TO"
$RUN "$TMP/probe.php" send "$TO" 2>&1
echo
echo "  'accepted' means Laravel handed it off cleanly -- it does NOT prove"
echo "  delivery. Check the inbox and the spam folder."

echo
echo "================ 7. LOG TAIL AFTER THE SEND ================"
sleep 2
if [ -r "$APP/storage/logs/laravel.log" ]; then
    tail -6 "$APP/storage/logs/laravel.log" | cut -c1-220
fi

echo
echo "================ DONE ================"

banner "SECTION C -- WRAPPER REPAIR (modifies /usr/local/sbin)"

STAMP=$(date +%F-%H%M)
BK=/root/cfp-wrappers-backup-$STAMP
mkdir -p "$BK"

echo "===== 1. BACKUP EXISTING WRAPPERS ====="
for f in oag-web-health oag-web-restart oag-web-config oag-laravel oag-frontend oag-web-apt; do
    if [ -f "/usr/local/sbin/$f" ]; then
        cp -p "/usr/local/sbin/$f" "$BK/"
        echo "  saved $f"
    fi
done
echo "backed up to $BK"

echo
echo "===== 2. WRITE oag-web-health (nginx-aware, never aborts early) ====="
cat > /usr/local/sbin/oag-web-health <<'HEALTH'
#!/usr/bin/env bash
# Read-only health check for the CFP box. Deliberately NOT `set -e`:
# a single failing check must not stop the remaining checks from running.
set -uo pipefail

API_HOST=cfpapidemo.oag.go.ug
WEB_HOST=cfp.oag.go.ug
DASH_HOST=cfpdemo.oag.go.ug

echo "================ SERVICES ================"
for svc in nginx php8.2-fpm php8.3-fpm supervisor mysql ssh ufw fail2ban auditd wazuh-agent; do
    printf '%-16s %s\n' "$svc" "$(systemctl is-active "$svc" 2>/dev/null || echo 'not-found')"
done

echo
echo "================ NGINX CONFIG ================"
nginx -t 2>&1

echo
echo "---- vhost files (0 bytes = BROKEN, this caused the Dec 2026 outage) ----"
for f in /etc/nginx/sites-enabled/*; do
    target=$(readlink -f "$f")
    size=$(stat -c %s "$target" 2>/dev/null || echo 0)
    if [ "$size" -eq 0 ]; then
        printf '  %-40s %8s bytes   <-- EMPTY, BROKEN\n' "$(basename "$f")" "$size"
    else
        printf '  %-40s %8s bytes   ok\n' "$(basename "$f")" "$size"
    fi
done

echo
echo "================ TLS CERT ================"
CERT=$(grep -rhRm1 -E '^[[:space:]]*ssl_certificate[[:space:]]' /etc/nginx/sites-enabled/ 2>/dev/null | awk '{print $2}' | tr -d ';')
if [ -n "${CERT:-}" ] && [ -f "$CERT" ]; then
    echo "  $CERT"
    openssl x509 -in "$CERT" -noout -subject -enddate 2>/dev/null | sed 's/^/  /'
else
    echo "  could not resolve cert path"
fi

echo
echo "================ LISTENERS ================"
ss -ltnp 2>/dev/null | grep -E ':(80|443|3000|3306)\b' || echo "  none of 80/443/3000/3306 listening"

echo
echo "---- port 3000 owner (systemd cfpwebapp vs pm2) ----"
echo "  systemd cfpwebapp: $(systemctl is-active cfpwebapp 2>/dev/null || echo 'not-found')"
if ss -ltnp 2>/dev/null | grep -q ':3000\b'; then
    echo "  port 3000:         LISTENING"
    echo "  NOTE: if cfpwebapp is inactive but 3000 is listening, pm2 owns the"
    echo "        process. Do NOT run 'oag-web-restart cfpwebapp' -- it will"
    echo "        fail with EADDRINUSE. Use pm2 instead."
else
    echo "  port 3000:         NOT listening"
fi

echo
echo "================ HTTP CHECKS ================"
for h in "$API_HOST" "$WEB_HOST" "$DASH_HOST"; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "https://$h/" 2>/dev/null)
    printf '  %-28s HTTP %s\n' "$h" "${code:-timeout}"
done

echo
echo "---- API is really Laravel, not the Next.js fallthrough ----"
V=$(curl -sI --max-time 10 "https://$API_HOST/api/login" 2>/dev/null | grep -i '^vary' | tr -d '\r')
echo "  $V"
case "$V" in
    *rsc*|*next-router*) echo "  FAIL: API domain is being served by the Next.js app. Check the vhost." ;;
    *Origin*|*origin*)   echo "  OK: Laravel is answering." ;;
    *)                   echo "  UNKNOWN: no Vary header returned." ;;
esac

echo
echo "================ LARAVEL LOG (last 20 errors) ================"
if [ -r /var/www/oagapi/storage/logs/laravel.log ]; then
    grep -a 'production.ERROR' /var/www/oagapi/storage/logs/laravel.log 2>/dev/null \
        | tail -20 | cut -c1-200 || echo "  no errors found"
else
    echo "  log not readable from this account"
fi

echo
echo "================ DISK ================"
df -h / /var 2>/dev/null | sed 's/^/  /'
HEALTH
chmod 0755 /usr/local/sbin/oag-web-health
echo "  written"

echo
echo "===== 3. WRITE oag-web-restart (nginx targets, apache2 removed) ====="
cat > /usr/local/sbin/oag-web-restart <<'RESTART'
#!/usr/bin/env bash
# Restricted service control for web admins. Only the targets listed below
# are permitted. apache2 was removed: this box has run nginx since Aug 2026.
set -uo pipefail

usage() {
    cat <<USAGE
usage: oag-web-restart <target>

  nginx-test      run 'nginx -t' only, change nothing  (ALWAYS DO THIS FIRST)
  nginx-reload    graceful reload, no dropped connections
  nginx           full restart (brief downtime; prefer nginx-reload)
  php8.2-fpm      restart PHP-FPM 8.2  (the API runs on this socket)
  php8.3-fpm      restart PHP-FPM 8.3
  supervisor      restart supervisor (queue workers)
  cfpwebapp       restart the Next.js systemd unit -- see warning below
  daemon-reload   systemctl daemon-reload

WARNING: cfpwebapp may be owned by pm2, not systemd. Run oag-web-health
first; if it reports cfpwebapp inactive while port 3000 is listening, do
NOT use this target -- it will fail with EADDRINUSE.
USAGE
}

TARGET="${1:-}"
[ -z "$TARGET" ] && { usage; exit 1; }

case "$TARGET" in
    nginx-test)
        exec nginx -t
        ;;
    nginx-reload)
        nginx -t || { echo "config test FAILED - refusing to reload"; exit 1; }
        exec systemctl reload nginx
        ;;
    nginx)
        nginx -t || { echo "config test FAILED - refusing to restart"; exit 1; }
        exec systemctl restart nginx
        ;;
    php8.2-fpm|php8.3-fpm|supervisor|cfpwebapp)
        exec systemctl restart "$TARGET"
        ;;
    daemon-reload)
        exec systemctl daemon-reload
        ;;
    -h|--help|help)
        usage; exit 0
        ;;
    *)
        echo "refused: '$TARGET' is not an allowed target"
        echo
        usage
        exit 1
        ;;
esac
RESTART
chmod 0755 /usr/local/sbin/oag-web-restart
echo "  written"

echo
echo "===== 4. WRITE oag-web-config (read-only config viewer) ====="
cat > /usr/local/sbin/oag-web-config <<'VIEWER'
#!/usr/bin/env bash
# Read-only viewer for nginx config. Cannot modify anything.
# Exists because web admins could not read /etc/nginx/sites-available,
# which is how a 0-byte vhost went unnoticed for three months.
set -uo pipefail

case "${1:-list}" in
    list)
        echo "---- sites-available ----"
        ls -la /etc/nginx/sites-available/
        echo
        echo "---- sites-enabled ----"
        ls -la /etc/nginx/sites-enabled/
        ;;
    show)
        F="${2:-}"
        [ -z "$F" ] && { echo "usage: oag-web-config show <vhost-name>"; exit 1; }
        case "$F" in
            */*|..*) echo "refused: name only, no paths"; exit 1 ;;
        esac
        P="/etc/nginx/sites-available/$F"
        [ -f "$P" ] || { echo "no such vhost: $F"; exit 1; }
        echo "---- $P ($(stat -c %s "$P") bytes) ----"
        cat "$P"
        ;;
    main)
        cat /etc/nginx/nginx.conf
        ;;
    *)
        echo "usage: oag-web-config [list | show <vhost> | main]"
        exit 1
        ;;
esac
VIEWER
chmod 0755 /usr/local/sbin/oag-web-config
echo "  written"

echo
echo "===== 5. SYNTAX CHECK ALL THREE ====="
FAILED=0
for f in oag-web-health oag-web-restart oag-web-config; do
    if bash -n "/usr/local/sbin/$f"; then
        echo "  $f  OK"
    else
        echo "  $f  SYNTAX ERROR - restoring original"
        cp -p "$BK/$f" "/usr/local/sbin/$f" 2>/dev/null && echo "    restored" || echo "    no original to restore"
        FAILED=1
    fi
done
[ "$FAILED" -eq 1 ] && { echo "ABORTED: see above"; exit 1; }

echo
echo "===== 6. SMOKE TEST ====="
/usr/local/sbin/oag-web-restart --help >/dev/null && echo "  oag-web-restart  responds"
/usr/local/sbin/oag-web-config list >/dev/null && echo "  oag-web-config   responds"
/usr/local/sbin/oag-web-health | tail -40

echo
echo "===== 7. CURRENT SUDO RULES (not modified - for review only) ====="
echo "The new 'oag-web-config' wrapper and the nginx targets are only usable"
echo "by a web admin if sudoers permits them. Nothing below has been changed."
echo
grep -rn 'oag-' /etc/sudoers /etc/sudoers.d/ 2>/dev/null || echo "  (no oag- rules found)"

echo
echo "===== DONE - originals in $BK ====="

banner "CHECKUP COMPLETE"
echo "Backups left on the box:"
ls -la /root/cfp-wrappers-backup-* 2>/dev/null | tail -3
echo
echo "Next step is patching, from security/php-node-security-patch.md"
echo "sections 2.3 (PHP) and 2.4 (Node) -- NOT from this script."
