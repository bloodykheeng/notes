#!/usr/bin/env bash
# =====================================================================
#  CFP: repair repository ownership, then deploy
#
#  The previous run failed at:
#      fatal: .git/index: index file open failed: Permission denied
#  so nothing was deployed. .git is not writable by the app user,
#  left behind by an earlier pull run as root.
#
#    A. MEASURE   time a geo-IP lookup with the code as it stands
#    B. REPAIR    fix ownership of the repository
#    C. DEPLOY    pull, rebuild config cache, restart workers
#    D. VERIFY    confirm each change landed
#    E. MEASURE   same lookup again, for the before/after
#
#  Run:  sudo bash /root/cfp-fix-git-and-deploy.sh
# =====================================================================

set -uo pipefail

APP=/var/www/oagapi
OWNER=www-data
GROUP=www-data

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

# Times Location::get() for a private address -- the case every internal
# user hits. Writes its own bootstrap each time so it reflects whatever
# code is currently on disk.
measure_geo() {
    local tmp
    tmp=$(mktemp -d /tmp/cfp-geo.XXXXXX)
    chmod 0711 "$tmp"
    cat > "$tmp/geo.php" <<'PHPGEO'
<?php
require '/var/www/oagapi/vendor/autoload.php';
$app = require '/var/www/oagapi/bootstrap/app.php';
$app->make(Illuminate\Contracts\Console\Kernel::class)->bootstrap();

echo '  driver   : ' . config('location.driver', '(package default)') . PHP_EOL;
$fb = config('location.fallbacks');
echo '  fallbacks: ' . (is_array($fb) ? (count($fb) ?: 0) . ' configured' : '(package default: 4)') . PHP_EOL;

foreach (['172.16.190.3', '10.212.134.9'] as $ip) {
    $t = microtime(true);
    try {
        $p = Stevebauman\Location\Facades\Location::get($ip);
        $r = $p ? 'resolved' : 'no result';
    } catch (\Throwable $e) {
        $r = 'threw ' . get_class($e);
    }
    printf("  %-16s %-12s %6.2f s\n", $ip, $r, microtime(true) - $t);
}
PHPGEO
    chown "$OWNER" "$tmp/geo.php"
    sudo -u "$OWNER" env HOME="$tmp" php "$tmp/geo.php" 2>&1
    rm -rf "$tmp"
}

banner "SECTION A -- GEO LOOKUP, BEFORE"
echo "  Timing an internal address: ip-api returns 'private range', the"
echo "  package treats that as empty, and then tries every fallback."
measure_geo

banner "SECTION B -- REPAIR REPOSITORY OWNERSHIP"

echo "--- what is wrong ---"
ls -ld "$APP/.git" "$APP/.git/index" 2>&1 | sed 's/^/  /'
echo
echo "--- files under the project not owned by $OWNER ---"
find "$APP" -not -user "$OWNER" -printf '%u %p\n' 2>/dev/null | head -20 | sed 's/^/  /'
echo -n "  total: "
find "$APP" -not -user "$OWNER" 2>/dev/null | wc -l

echo
echo "--- stale lock file? ---"
if [ -f "$APP/.git/index.lock" ]; then
    echo "  found .git/index.lock -- removing (no git process should be running)"
    rm -f "$APP/.git/index.lock"
else
    echo "  none"
fi

echo
echo "--- fixing ownership ---"
chown -R "$OWNER:$GROUP" "$APP"
echo "  chown -R $OWNER:$GROUP $APP   done"

# .env holds the database password and the Firebase private key. The
# recursive chown above does not change its mode, but assert it anyway.
if [ -f "$APP/.env" ]; then
    chmod 640 "$APP/.env"
    echo -n "  .env: "; stat -c '%U:%G %a' "$APP/.env"
fi

echo
echo "--- confirming it is writable by $OWNER now ---"
sudo -u "$OWNER" test -w "$APP/.git/index" && echo "  .git/index writable  OK" || echo "  STILL NOT WRITABLE"

banner "SECTION C -- DEPLOY"

echo "--- before ---"
sudo -u "$OWNER" git -C "$APP" log --oneline -1 2>&1
echo
echo "--- pulling ---"
sudo -u "$OWNER" git -C "$APP" pull 2>&1
echo
echo "--- after ---"
sudo -u "$OWNER" git -C "$APP" log --oneline -1 2>&1

echo
echo "--- rebuilding config cache ---"
sudo -u "$OWNER" php "$APP/artisan" config:cache 2>&1

echo
echo "--- restarting queue workers ---"
supervisorctl restart cfpapi-worker:* >/dev/null 2>&1
sleep 3
supervisorctl status 2>&1 | grep -c RUNNING | sed 's/^/  workers running: /'

echo
echo "--- restarting php-fpm so opcache drops the old files ---"
systemctl reload php8.2-fpm && echo "  php8.2-fpm reloaded"

banner "SECTION D -- VERIFY"

check() {
    printf '  %-46s ' "$1"
    if grep -q "$2" "$3" 2>/dev/null; then echo "YES"; else echo "NO  <-- did not land"; fi
}
check "audit logging queued (this is the 16s)" 'LogActivityJob::dispatch'              "$APP/app/Traits/Loggable.php"
check "OTP email queued"                       'SendEmailNotificationToUsersJob'       "$APP/app/Http/Controllers/AuthController.php"
check "SMS queued"                             'SendSmsNotificationToUsersJob'         "$APP/app/Http/Controllers/AuthController.php"
check "HTTP client has a timeout"              'connectTimeout'                        "$APP/app/Traits/SendsSmsNotification.php"
check "guarded geo-IP driver present"          'GuardedIpApiDriver'                    "$APP/config/location.php"

echo
echo "--- queue depth ---"
sudo -u "$OWNER" php "$APP/artisan" queue:monitor database:default 2>&1 | tail -3 | sed 's/^/  /'

banner "SECTION E -- GEO LOOKUP, AFTER"
echo "  Private addresses should now return instantly without any"
echo "  outbound call at all."
measure_geo

banner "DONE"
echo "Log in from the dashboard and time it. Compare sections A and E:"
echo "that difference, multiplied by the number of logActivity calls in"
echo "the request, is what the login was spending."
