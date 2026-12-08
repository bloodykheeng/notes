#!/usr/bin/env bash
# =====================================================================
#  CFP: deploy the pending commits
#
#  Usage:
#    sudo bash cfp-deploy-any-route.sh <token>              # over https
#    sudo bash cfp-deploy-any-route.sh /root/update.bundle  # from a bundle
#
#  Previous revisions reported "REJECTED" for every failure, because
#  the check ran as:
#
#      sudo -u www-data git ... >/dev/null 2>&1
#
#  /var/www/oagapi/.git has been owned by root since an earlier pull
#  was run as root, so git refused before it ever reached the network
#  ("detected dubious ownership", or a plain permission error on
#  .git/index). Discarding stderr turned a file-ownership bug into
#  what looked like a credential problem, and three good tokens were
#  blamed for it.
#
#  So: ownership is repaired FIRST, before any git runs, and git's
#  errors are shown.
# =====================================================================

set -uo pipefail

APP=/var/www/oagapi
RUNUSER=www-data
PROJECT=dbuwembo/oagapibeta
ARG1="${1:-}"
ARG2="${2:-}"

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- REPAIR OWNERSHIP (this is what was actually broken)"

echo "--- who owns the repository now ---"
stat -c '  %-34s %U:%G' "$APP" "$APP/.git" "$APP/.git/index" 2>&1

echo
echo "--- handing the whole tree back to $RUNUSER ---"
# Everything, not just storage/. git refuses to operate in a tree owned
# by another user, which is the failure we have been chasing.
chown -R "$RUNUSER:$RUNUSER" "$APP"
chmod 640 "$APP/.env" 2>/dev/null
[ -f "$APP/.git/config" ] && chmod 600 "$APP/.git/config"

usermod -aG "$RUNUSER" oagapi 2>/dev/null
for d in "$APP/storage" "$APP/bootstrap/cache"; do
    [ -d "$d" ] || continue
    chmod -R g+w "$d" 2>/dev/null
    find "$d" -type d -exec chmod g+s {} \; 2>/dev/null
    setfacl -R  -m g:"$RUNUSER":rwx "$d" 2>/dev/null
    setfacl -R -d -m g:"$RUNUSER":rwx "$d" 2>/dev/null
done

echo "--- after ---"
stat -c '  %-34s %U:%G' "$APP" "$APP/.git" "$APP/.git/index" 2>&1
sudo -u oagapi test -w "$APP/storage/logs" \
    && echo "  oagapi can write storage/logs  OK" \
    || echo "  oagapi cannot write storage/logs"

echo
echo "--- can git operate in this tree at all? ---"
sudo -u "$RUNUSER" git -C "$APP" status --short --branch 2>&1 | head -5 | sed 's/^/  /'
if ! sudo -u "$RUNUSER" git -C "$APP" rev-parse HEAD >/dev/null 2>&1; then
    echo
    echo "  git still cannot read the repository. Read the error above."
    echo "  Nothing was deployed."
    exit 1
fi
echo "  git is working as $RUNUSER"

banner "SECTION B -- CHOOSE A ROUTE"

ROUTE=""

case "$ARG1" in
    */*|*.bundle)
        if [ ! -f "$ARG1" ]; then
            echo "  ABORT: '$ARG1' does not exist."
            echo "  That looks like a file path, so nothing else was attempted."
            exit 1
        fi
        ;;
esac

if [ -n "$ARG1" ] && [ -f "$ARG1" ]; then
    echo "Argument is a file -- treating it as a git bundle."
    echo
    echo "--- verifying the bundle ---"
    if sudo -u "$RUNUSER" git -C "$APP" bundle verify "$ARG1" 2>&1 | sed 's/^/  /'; then
        ROUTE="bundle"
    else
        echo "  bundle did not verify; not using it"
    fi

elif [ -n "$ARG1" ] && [ -n "$ARG2" ]; then
    echo "Two arguments -- username and token."
    GITUSER="$ARG1"; GITTOKEN="$ARG2"
    ROUTE="https"

elif [ -n "$ARG1" ]; then
    echo "One argument, not a file -- treating it as a personal access token."
    GITUSER="oauth2"; GITTOKEN="$ARG1"
    ROUTE="https"

else
    echo "  No argument given. Nothing to deploy from."
    exit 1
fi

if [ "$ROUTE" = "https" ]; then
    echo
    echo "  length of the value received: ${#GITTOKEN}"
    case "$GITTOKEN" in
        *[![:print:]]*) echo "  WARNING: it contains a non-printable character; the paste was mangled." ;;
        *" "*)          echo "  WARNING: it contains a space." ;;
    esac

    git -C "$APP" remote set-url origin \
        "https://$GITUSER:$GITTOKEN@gitlab.com/$PROJECT.git"
    chmod 600 "$APP/.git/config"
    chown "$RUNUSER:$RUNUSER" "$APP/.git/config"
    echo "  remote updated; .git/config is 600 $RUNUSER (it holds a credential)"

    echo
    echo "--- testing it, with git's error shown in full this time ---"
    if sudo -u "$RUNUSER" GIT_TERMINAL_PROMPT=0 \
         git -C "$APP" ls-remote --heads origin 2>&1 | sed 's/^/  /'; then
        echo "  authenticates OK"
    else
        echo
        echo "  Failed. The message above is the real reason -- read it."
        echo "  Nothing was deployed."
        exit 1
    fi
fi

banner "SECTION C -- DEPLOY VIA ${ROUTE^^}"

echo "--- before ---"
sudo -u "$RUNUSER" git -C "$APP" log --oneline -1 2>&1

echo
case "$ROUTE" in
    bundle)
        echo "--- pulling from the bundle ---"
        sudo -u "$RUNUSER" git -C "$APP" pull "$ARG1" farouk 2>&1
        ;;
    https)
        echo "--- fetching over https ---"
        sudo -u "$RUNUSER" GIT_TERMINAL_PROMPT=0 git -C "$APP" fetch origin farouk 2>&1
        sudo -u "$RUNUSER" git -C "$APP" merge --ff-only origin/farouk 2>&1
        ;;
esac

echo
echo "--- restoring ownership again ---"
chown -R "$RUNUSER:$RUNUSER" "$APP"
chmod 640 "$APP/.env" 2>/dev/null
[ -f "$APP/.git/config" ] && chmod 600 "$APP/.git/config"
for d in "$APP/storage" "$APP/bootstrap/cache"; do
    [ -d "$d" ] && chmod -R g+w "$d" 2>/dev/null
done
echo "  done"

echo
echo "--- after ---"
sudo -u "$RUNUSER" git -C "$APP" log --oneline -1 2>&1

echo
echo "--- rebuilding config cache ---"
sudo -u "$RUNUSER" php "$APP/artisan" config:cache 2>&1

echo
echo "--- restarting workers and php-fpm ---"
supervisorctl restart cfpapi-worker:* >/dev/null 2>&1
sleep 3
supervisorctl status 2>&1 | grep -c RUNNING | sed 's/^/  workers running: /'
systemctl reload php8.2-fpm && echo "  php8.2-fpm reloaded"

banner "SECTION D -- VERIFY"

FAIL=0
check() {
    printf '  %-46s ' "$1"
    if grep -q "$2" "$3" 2>/dev/null; then echo "YES"; else echo "NO  <-- did not land"; FAIL=1; fi
}
check "audit logging queued (this is the 16s)" 'LogActivityJob::dispatch'        "$APP/app/Traits/Loggable.php"
check "OTP email queued"                       'SendEmailNotificationToUsersJob' "$APP/app/Http/Controllers/AuthController.php"
check "SMS queued"                             'SendSmsNotificationToUsersJob'   "$APP/app/Http/Controllers/AuthController.php"
check "HTTP client has a timeout"              'connectTimeout'                  "$APP/app/Traits/SendsSmsNotification.php"
check "guarded geo-IP driver present"          'GuardedIpApiDriver'              "$APP/config/location.php"
[ "$FAIL" -eq 0 ] && echo "  all changes present" || echo "  SOMETHING DID NOT LAND -- read the pull output above"

banner "SECTION E -- GEO LOOKUP TIMING"
echo "  Was 4.46s and 3.30s. Should now be effectively zero."
TMP=$(mktemp -d /tmp/cfp-geo.XXXXXX); chmod 0711 "$TMP"
cat > "$TMP/geo.php" <<'PHPGEO'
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
chown "$RUNUSER" "$TMP/geo.php"
sudo -u "$RUNUSER" env HOME="$TMP" php "$TMP/geo.php" 2>&1
rm -rf "$TMP"

banner "DONE -- now time a login from the dashboard"
