#!/usr/bin/env bash
# =====================================================================
#  CFP: deploy by whichever route works
#
#  No account on the box can authenticate to the HTTPS GitLab remote,
#  and SSH is not available: outbound port 22 is blocked and the
#  service is disabled by policy. Outbound 443 does work -- an earlier
#  attempt reached GitLab and was refused on authentication, which is
#  a reply rather than a block. So there are two routes:
#
#    BUNDLE  a git bundle copied onto the box. Needs no credentials at
#            all, on the box or anywhere else.
#    TOKEN   a GitLab token over HTTPS. A project-scoped deploy token
#            is preferable to a personal access token, which carries
#            the owner's access to every project they can see.
#
#  Usage:
#    sudo bash cfp-deploy-any-route.sh /root/update.bundle    # bundle
#    sudo bash cfp-deploy-any-route.sh <token>                # PAT
#    sudo bash cfp-deploy-any-route.sh <user> <token>         # deploy token
#
#  A first argument that looks like a path but does not exist aborts,
#  rather than quietly falling through to another route.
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

# A path that does not exist must stop here, not quietly fall through to
# some other route. The previous version treated a missing bundle as "no
# argument given" and went off testing SSH instead, which read like the
# bundle had been rejected.
case "$ARG1" in
    */*|*.bundle)
        if [ ! -f "$ARG1" ]; then
            echo "  ABORT: '$ARG1' does not exist."
            echo "  That looks like a file path, so nothing else was attempted."
            exit 1
        fi
        ;;
esac

# SSH is not a route on this box: outbound port 22 is blocked
# ('Network is unreachable'), so a registered key would not help.
# Outbound 443 does work -- an earlier attempt reached GitLab and was
# refused on authentication, which is a reply, not a block.

# --- bundle -----------------------------------------------------------
if [ -n "$ARG1" ] && [ -f "$ARG1" ]; then
    echo "Argument is a file -- treating it as a git bundle."
    echo
    echo "--- verifying the bundle ---"
    if sudo -u "$RUNUSER" git -C "$APP" bundle verify "$ARG1" 2>&1 | sed 's/^/  /'; then
        ROUTE="bundle"
    else
        echo "  bundle did not verify; not using it"
    fi

# --- username + token -------------------------------------------------
elif [ -n "$ARG1" ] && [ -n "$ARG2" ]; then
    echo "Two arguments -- using them as username and token."
    GITUSER="$ARG1"; GITTOKEN="$ARG2"
    ROUTE="https"

# --- a bare token (personal access token) -----------------------------
elif [ -n "$ARG1" ]; then
    echo "One argument, not a file -- using it as a personal access token."
    echo "(GitLab accepts any username with a PAT; 'oauth2' is conventional.)"
    GITUSER="oauth2"; GITTOKEN="$ARG1"
    ROUTE="https"

else
    echo "  No argument given, and no credentials are stored on this box."
    echo
    echo "  SSH is not an option here: outbound port 22 is blocked."
fi

if [ "$ROUTE" = "https" ]; then
    echo
    echo "--- reachability of gitlab.com:443 ---"
    if timeout 10 bash -c 'exec 3<>/dev/tcp/gitlab.com/443' 2>/dev/null; then
        echo "  reachable"
    else
        echo "  NOT reachable -- this is a firewall problem, not a credential one"
        ROUTE=""
    fi
fi

if [ "$ROUTE" = "https" ]; then
    git -C "$APP" remote set-url origin \
        "https://$GITUSER:$GITTOKEN@gitlab.com/dbuwembo/oagapibeta.git"
    # .git/config now holds a credential in cleartext.
    chmod 600 "$APP/.git/config"
    chown "$RUNUSER:$RUNUSER" "$APP/.git/config"
    echo "  remote updated; .git/config set to 600 $RUNUSER (it holds a credential)"
    echo
    echo "--- testing the credential ---"
    if sudo -u "$RUNUSER" GIT_TERMINAL_PROMPT=0 git -C "$APP" ls-remote --heads origin >/dev/null 2>&1; then
        echo "  authenticates OK"
    else
        echo "  REJECTED. Either the token is wrong, expired, or lacks read access."
        echo "  The remote has been left pointing at it; rerun with a good token."
        ROUTE=""
    fi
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
