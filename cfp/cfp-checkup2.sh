#!/usr/bin/env bash
# =====================================================================
#  CFP CHECKUP, ROUND 2
#
#    A. WHY IS PHP NOT UPGRADABLE?   read-only diagnosis
#    B. MAIL TEST (fixed)            sends one test message
#    C. WRAPPER RE-FIX               cert lookup + full health output
#
#  Section A runs when apt reports no PHP upgrade candidate even though
#  the upstream repo has published one. It finds out why.
#
#  Two of round 1's own bugs are fixed here:
#    * the mail probe required bootstrap/app.php without first loading
#      vendor/autoload.php, so every mail check died with
#      'Class "Illuminate\Foundation\Application" not found'
#    * oag-web-health's cert lookup used grep -m1, which limits per FILE,
#      so it collected three paths and then failed the -f test
#
#  Restarts nothing. Does not install anything.
#
#  Run:  sudo bash /root/cfp-checkup2.sh you@example.com
# =====================================================================

set -uo pipefail

TO="${1:-}"
if [ -z "$TO" ]; then
    echo "usage: sudo bash cfp-checkup2.sh <recipient@address>"
    exit 1
fi

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- WHY IS PHP NOT UPGRADABLE?"
# When PHP comes from deb.sury.org but `apt list
# --upgradable` offers no PHP package at all, either that repo is not
# being fetched or its entry is broken. Round 1 hid the answer by
# running apt-get update with -qq and stderr discarded; this shows it.

echo "================ APT SOURCES ================"
ls -la /etc/apt/sources.list.d/ 2>/dev/null | sed 's/^/  /'
echo
echo "  --- contents ---"
for f in /etc/apt/sources.list.d/*; do
    [ -f "$f" ] || continue
    echo "  == $f"
    grep -vE '^\s*(#|$)' "$f" 2>/dev/null | sed 's/^/     /'
done
echo
echo "  --- any sury/ondrej entry anywhere? ---"
grep -rn 'sury\|ondrej' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | sed 's/^/  /' \
    || echo "  NONE FOUND -- PHP did not come from the usual repo, stop and find out"

echo
echo "================ APT UPDATE, ERRORS VISIBLE ================"
apt-get update 2>&1 | sed 's/^/  /'

echo
echo "================ WHAT APT OFFERS FOR PHP ================"
for p in php8.2-fpm php8.2-cli php8.3-fpm php8.3-cli; do
    dpkg -l "$p" >/dev/null 2>&1 || continue
    echo "  == $p"
    apt-cache policy "$p" 2>/dev/null | sed 's/^/     /'
done
echo
echo "  Check the Candidate against the fixed versions in"
echo "  If Candidate still equals Installed after a clean apt update, the"
echo "  sury repo is not reachable from this network -- that is a firewall"
echo "  request, not a Laravel problem."

echo
echo "================ UNATTENDED-UPGRADES: IS IT ACTUALLY WORKING? ================"
echo "  Many packages pending while unattended-upgrades reports active"
echo "  means it is not actually applying them."
echo "  --- last runs ---"
tail -20 /var/log/unattended-upgrades/unattended-upgrades.log 2>/dev/null | sed 's/^/  /' \
    || echo "  no unattended-upgrades log"
echo "  --- allowed origins ---"
grep -A10 'Allowed-Origins' /etc/apt/apt.conf.d/50unattended-upgrades 2>/dev/null \
    | grep -vE '^\s*//' | sed 's/^/  /'

banner "SECTION B -- MAIL TEST (fixed)"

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
require '/var/www/oagapi/vendor/autoload.php';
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

banner "SECTION C -- WRAPPER RE-FIX"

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
CERT=$(grep -rhRm1 -E '^[[:space:]]*ssl_certificate[[:space:]]' /etc/nginx/sites-enabled/ 2>/dev/null | awk '{print $2}' | tr -d ';' | head -1)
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
/usr/local/sbin/oag-web-health

echo
echo "===== 7. CURRENT SUDO RULES (not modified - for review only) ====="
echo "The new 'oag-web-config' wrapper and the nginx targets are only usable"
echo "by a web admin if sudoers permits them. Nothing below has been changed."
echo
grep -rn 'oag-' /etc/sudoers /etc/sudoers.d/ 2>/dev/null || echo "  (no oag- rules found)"

echo
echo "===== DONE - originals in $BK ====="

banner "ROUND 2 COMPLETE"
