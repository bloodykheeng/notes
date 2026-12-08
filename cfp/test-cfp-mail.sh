#!/usr/bin/env bash
# Diagnose outbound mail from the CFP Laravel API.
#
# Does NOT use `artisan tinker`: psysh needs a writable HOME, and www-data's
# home is /var/www which it cannot write to, so tinker dies before running
# anything. This bootstraps the framework directly instead.
#
# Read-only except for the single test message in step 6.
# Never prints MAIL_PASSWORD.
#
# Run:  sudo bash /root/test-cfp-mail.sh someone@example.com

set -uo pipefail

APP=/var/www/oagapi
TO="${1:-}"

if [ -z "$TO" ]; then
    echo "usage: sudo bash test-cfp-mail.sh <recipient@address>"
    echo "       (steps 1-5 are read-only; step 6 sends one real message)"
    exit 1
fi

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
