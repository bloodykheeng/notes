#!/usr/bin/env bash
# Diagnose outbound mail from the CFP Laravel API.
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

cd "$APP" || { echo "ABORT: $APP not found"; exit 1; }

# Run artisan as whoever owns the logs, NEVER as root -- root-owned files
# under storage/ are what broke the app after the August deploy.
OWNER=$(stat -c %U "$APP/storage/logs" 2>/dev/null || stat -c %U "$APP")
echo "running artisan as: $OWNER"
RUN="sudo -u $OWNER php artisan"

echo
echo "================ 1. MAIL CONFIG (as the app actually sees it) ================"
$RUN tinker --execute="
\$m = config('mail.default');
echo 'mailer      : ' . var_export(\$m, true) . PHP_EOL;
echo 'host        : ' . var_export(config(\"mail.mailers.\$m.host\"), true) . PHP_EOL;
echo 'port        : ' . var_export(config(\"mail.mailers.\$m.port\"), true) . PHP_EOL;
echo 'encryption  : ' . var_export(config(\"mail.mailers.\$m.encryption\"), true) . PHP_EOL;
echo 'username    : ' . var_export(config(\"mail.mailers.\$m.username\"), true) . PHP_EOL;
echo 'password set: ' . (config(\"mail.mailers.\$m.password\") ? 'YES' : 'NO -- THIS IS THE PROBLEM') . PHP_EOL;
echo 'from address: ' . var_export(config('mail.from.address'), true) . PHP_EOL;
echo 'from name   : ' . var_export(config('mail.from.name'), true) . PHP_EOL;
echo 'frontend_url: ' . var_export(config('app.frontend_url'), true) . PHP_EOL;
echo 'queue driver: ' . var_export(config('queue.default'), true) . PHP_EOL;
"
echo
echo "NOTE: any 'NULL' above means the value is missing from config/ -- under a"
echo "      cached config, env() returns null, so the mail silently never sends."
echo "      frontend_url NULL means every email button renders href=\"\"."

echo
echo "================ 2. CONFIG CACHE STATE ================"
if [ -f bootstrap/cache/config.php ]; then
    echo "  config IS cached ($(stat -c %y bootstrap/cache/config.php | cut -d. -f1))"
    echo "  -> .env edits have NO effect until: oag-laravel config-cache"
else
    echo "  config is NOT cached (reading .env live)"
fi

echo
echo "================ 3. CAN WE REACH THE SMTP SERVER? ================"
HOST=$($RUN tinker --execute="echo config('mail.mailers.'.config('mail.default').'.host');" 2>/dev/null | tr -d '\r\n ')
PORT=$($RUN tinker --execute="echo config('mail.mailers.'.config('mail.default').'.port');" 2>/dev/null | tr -d '\r\n ')
echo "  target: $HOST:$PORT"
if [ -n "$HOST" ] && [ -n "$PORT" ]; then
    if timeout 10 bash -c "cat < /dev/null > /dev/tcp/$HOST/$PORT" 2>/dev/null; then
        echo "  TCP connect: OK"
    else
        echo "  TCP connect: FAILED -- firewall or wrong host/port."
        echo "               Outbound 25/465/587 is often blocked on this network."
    fi
    echo "  --- SMTP banner ---"
    timeout 10 openssl s_client -connect "$HOST:$PORT" -starttls smtp -quiet 2>/dev/null </dev/null | head -3 \
        || timeout 10 bash -c "exec 3<>/dev/tcp/$HOST/$PORT; head -1 <&3" 2>/dev/null \
        || echo "  (no banner -- not necessarily fatal for port 465)"
else
    echo "  cannot test: host/port not resolved from config"
fi

echo
echo "================ 4. QUEUE WORKERS ================"
echo "  supervisor: $(systemctl is-active supervisor 2>/dev/null || echo not-found)"
supervisorctl status 2>/dev/null | sed 's/^/  /' || echo "  supervisorctl unavailable"
echo
echo "  --- failed jobs (mail that already died) ---"
$RUN queue:failed 2>&1 | tail -20

echo
echo "================ 5. RECENT MAIL ERRORS IN LOG ================"
if [ -r storage/logs/laravel.log ]; then
    grep -aiE 'swift|symfony.*mail|mailer|smtp|Failed to authenticate|Connection could not be established' \
        storage/logs/laravel.log 2>/dev/null | tail -15 | cut -c1-220 || echo "  none found"
else
    echo "  laravel.log not readable"
fi

echo
echo "================ 6. SEND A REAL TEST MESSAGE ================"
echo "  to: $TO"
$RUN tinker --execute="
try {
    \Illuminate\Support\Facades\Mail::raw(
        'CFP mail test sent ' . now()->toDateTimeString() . ' from ' . gethostname() . '. If you received this, outbound mail from the API works.',
        function (\$m) {
            \$m->to('$TO')->subject('CFP mail test ' . now()->format('H:i:s'));
        }
    );
    echo 'RESULT: accepted by the mail transport (no exception)' . PHP_EOL;
} catch (\Throwable \$e) {
    echo 'RESULT: FAILED' . PHP_EOL;
    echo get_class(\$e) . PHP_EOL;
    echo \$e->getMessage() . PHP_EOL;
}
"
echo
echo "  'accepted' means Laravel handed it off cleanly -- it does NOT prove"
echo "  delivery. Check the inbox, and the spam folder."

echo
echo "================ 7. LOG TAIL AFTER THE SEND ================"
sleep 2
if [ -r storage/logs/laravel.log ]; then
    tail -15 storage/logs/laravel.log | cut -c1-220
fi

echo
echo "================ DONE ================"
