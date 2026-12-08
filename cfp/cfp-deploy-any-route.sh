#!/usr/bin/env bash
# =====================================================================
#  CFP: deploy by whichever route works
#
#  No account on the box can authenticate to the HTTPS GitLab remote.
#  This tries three routes in order and uses the first that works:
#
#    1. SSH     root and webadmin both have ~/.ssh; if either key is
#               registered on GitLab, switch the remote to SSH.
#    2. BUNDLE  a git bundle copied onto the box needs no credentials
#               at all. Pass its path as the first argument.
#    3. TOKEN   a read-only GitLab deploy token. Pass name and token.
#
#  Usage:
#    sudo bash cfp-deploy-any-route.sh                       # try SSH
#    sudo bash cfp-deploy-any-route.sh /root/update.bundle   # bundle
#    sudo bash cfp-deploy-any-route.sh <token-name> <token>  # token
#
#  Whatever the route, ownership is restored afterwards and the oagapi
#  account is given back write access to storage.
# =====================================================================

set -uo pipefail

APP=/var/www/oagapi
RUNUSER=www-data
ARG1="${1:-}"
ARG2="${2:-}"

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- GIVE oagapi BACK WRITE ACCESS"

# oagapi is the account the oag-laravel wrapper runs artisan as, but it
# is in no group that can write storage/. That is independent of the
# deploy and worth fixing either way, or oag-laravel cannot write logs.
echo "--- before ---"
id oagapi 2>&1 | sed 's/^/  /'

usermod -aG "$RUNUSER" oagapi 2>/dev/null && echo "  added oagapi to $RUNUSER"
# Default ACL so files created later stay group-writable, which is what
# actually keeps two accounts able to share these directories.
for d in "$APP/storage" "$APP/bootstrap/cache"; do
    [ -d "$d" ] || continue
    chmod -R g+w "$d" 2>/dev/null
    find "$d" -type d -exec chmod g+s {} \; 2>/dev/null
    setfacl -R  -m g:"$RUNUSER":rwx "$d" 2>/dev/null
    setfacl -R -d -m g:"$RUNUSER":rwx "$d" 2>/dev/null
done
echo "  storage and bootstrap/cache: group-writable, setgid, default ACL set"

echo
echo "--- after ---"
id oagapi 2>&1 | sed 's/^/  /'
if sudo -u oagapi test -w "$APP/storage/logs"; then
    echo "  oagapi can write storage/logs  OK"
else
    echo "  oagapi still cannot write storage/logs"
    echo "  (group membership needs a new login shell to take effect;"
    echo "   the ACL above should cover it regardless)"
fi

banner "SECTION B -- CHOOSE A ROUTE"

ROUTE=""

# --- bundle, if the argument is a readable file -----------------------
if [ -n "$ARG1" ] && [ -f "$ARG1" ]; then
    echo "Argument is a file -- treating it as a git bundle."
    echo
    echo "--- verifying the bundle ---"
    if sudo -u "$RUNUSER" git -C "$APP" bundle verify "$ARG1" 2>&1 | sed 's/^/  /'; then
        ROUTE="bundle"
    else
        echo "  bundle did not verify; not using it"
    fi

# --- deploy token, if two arguments -----------------------------------
elif [ -n "$ARG1" ] && [ -n "$ARG2" ]; then
    echo "Two arguments -- treating them as a GitLab deploy token."
    git -C "$APP" remote set-url origin \
        "https://$ARG1:$ARG2@gitlab.com/dbuwembo/oagapibeta.git"
    chmod 640 "$APP/.git/config"
    chown "$RUNUSER:$RUNUSER" "$APP/.git/config"
    echo "  remote updated; .git/config set to 640 $RUNUSER (it now holds a credential)"
    if sudo -u "$RUNUSER" GIT_TERMINAL_PROMPT=0 git -C "$APP" ls-remote --heads origin >/dev/null 2>&1; then
        ROUTE="https"
        echo "  token works"
    else
        echo "  token did NOT work -- check it is a deploy token with read_repository"
    fi

# --- otherwise try SSH ------------------------------------------------
else
    echo "No argument -- testing whether an SSH key on this box is registered."
    echo
    for u in root webadmin; do
        id "$u" >/dev/null 2>&1 || continue
        printf '  %-10s ' "$u"
        OUT=$(sudo -u "$u" ssh -o StrictHostKeyChecking=accept-new \
                              -o BatchMode=yes -o ConnectTimeout=10 \
                              -T git@gitlab.com 2>&1)
        if echo "$OUT" | grep -qi 'Welcome to GitLab'; then
            echo "SSH key IS registered"
            echo "      $(echo "$OUT" | head -1)"
            git -C "$APP" remote set-url origin git@gitlab.com:dbuwembo/oagapibeta.git
            SSHUSER="$u"
            ROUTE="ssh"
            break
        else
            echo "no ($(echo "$OUT" | head -1 | cut -c1-60))"
        fi
    done
fi

if [ -z "$ROUTE" ]; then
    cat <<'NOROUTE'

  No route available. Nothing was deployed.

  Easiest next step, needing no credentials on this box at all: have
  the bundle emailed to you as an attachment, save it on the server,
  and run this script again with its path:

      sudo bash cfp-deploy-any-route.sh /root/oagapi-update.bundle

  Or create a read-only deploy token in GitLab
  (Settings -> Repository -> Deploy tokens, scope read_repository):

      sudo bash cfp-deploy-any-route.sh <token-name> <token>
NOROUTE
    exit 1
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
    ssh)
        echo "--- fetching over ssh as $SSHUSER ---"
        sudo -u "$SSHUSER" git -C "$APP" fetch origin farouk 2>&1
        sudo -u "$SSHUSER" git -C "$APP" merge --ff-only origin/farouk 2>&1
        ;;
esac

echo
echo "--- restoring ownership ---"
# Always, whatever the route. Fetching as another identity leaves
# objects owned by it, and skipping this is what broke the site in August.
chown -R "$RUNUSER:$RUNUSER" "$APP"
chmod 640 "$APP/.env" 2>/dev/null
[ -f "$APP/.git/config" ] && chmod 640 "$APP/.git/config"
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
[ "$FAIL" -eq 0 ] && echo "  all changes present" || echo "  SOMETHING DID NOT LAND -- stop and read the pull output above"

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
