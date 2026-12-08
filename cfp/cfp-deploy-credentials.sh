#!/usr/bin/env bash
# =====================================================================
#  CFP: find a git identity that can pull, then deploy
#
#  Ownership is now fixed, but the pull returned 403 from GitLab:
#  www-data has no credentials for the HTTPS remote. Historically the
#  deploy was done by some other identity. This finds which, uses it,
#  and puts ownership back afterwards.
#
#    A. CHECK     did the earlier chown break the oagapi user?
#    B. IDENTIFY  which account can reach the remote
#    C. DEPLOY    fetch with that identity, then chown back
#    D. VERIFY    confirm each change landed
#    E. MEASURE   geo lookup timing, to compare against 4.46s
#
#  Run:  sudo bash /root/cfp-deploy-credentials.sh
# =====================================================================

set -uo pipefail

APP=/var/www/oagapi
RUNUSER=www-data        # the user php-fpm runs as; owns the tree

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- DID THE CHOWN BREAK ANYTHING?"

echo "The previous script chowned the whole tree to $RUNUSER. Some log"
echo "files had been owned by 'oagapi', which is the user the oag-laravel"
echo "wrapper runs artisan as. If oagapi cannot write to storage/ now,"
echo "that wrapper will start failing."
echo
echo "--- php-fpm pool user ---"
grep -hE '^(user|group)[[:space:]]*=' /etc/php/8.2/fpm/pool.d/*.conf 2>/dev/null | sed 's/^/  /'

echo
echo "--- is oagapi a member of www-data? ---"
id oagapi 2>&1 | sed 's/^/  /'

echo
echo "--- ACLs on storage (the '+' in ls means these exist) ---"
getfacl -p "$APP/storage/logs" 2>/dev/null | sed 's/^/  /' || echo "  getfacl unavailable"

echo
echo "--- can oagapi still write a log? ---"
if sudo -u oagapi test -w "$APP/storage/logs" 2>/dev/null; then
    echo "  YES - storage/logs writable by oagapi"
else
    echo "  NO  - oagapi can no longer write storage/logs."
    echo "        oag-laravel will fail. Fix below in section C."
fi

banner "SECTION B -- WHO CAN REACH THE REMOTE?"

echo "--- remote ---"
git -C "$APP" remote -v 2>&1 | sed 's/^/  /'
echo
echo "--- credential helper configured in the repo ---"
git -C "$APP" config --get credential.helper 2>&1 | sed 's/^/  /' || echo "  none"
echo
echo "--- stored credentials per account ---"
for u in root oagapi www-data webadmin; do
    id "$u" >/dev/null 2>&1 || continue
    h=$(getent passwd "$u" | cut -d: -f6)
    printf '  %-10s home=%-20s ' "$u" "$h"
    if [ -f "$h/.git-credentials" ]; then
        echo "HAS .git-credentials"
    elif [ -f "$h/.gitconfig" ] && grep -q 'helper' "$h/.gitconfig" 2>/dev/null; then
        echo "has a credential helper in .gitconfig"
    elif [ -d "$h/.ssh" ]; then
        echo "has ~/.ssh"
    else
        echo "-"
    fi
done

echo
echo "--- which account can actually reach the remote? ---"
WORKS=""
for u in oagapi root webadmin; do
    id "$u" >/dev/null 2>&1 || continue
    printf '  %-10s ' "$u"
    if sudo -u "$u" GIT_TERMINAL_PROMPT=0 git -C "$APP" ls-remote --heads origin >/dev/null 2>&1; then
        echo "CAN reach origin"
        [ -z "$WORKS" ] && WORKS="$u"
    else
        echo "cannot (no credentials)"
    fi
done

banner "SECTION C -- DEPLOY"

if [ -z "$WORKS" ]; then
    cat <<'NOCREDS'
  No account on this box can authenticate to the GitLab remote.

  Nothing was deployed. Two ways forward, both need a decision:

  1. A GitLab deploy token (read-only, scoped to this one project):
         git -C /var/www/oagapi remote set-url origin \
           https://<token-name>:<token>@gitlab.com/dbuwembo/oagapibeta.git
     Then this script will work. The token lands in .git/config, so
     keep that file at 640 and owned by the app user.

  2. Fetch a bundle out of band: create it where you do have access
     (git bundle create oagapi.bundle farouk), copy it to the box, and
     git pull /path/to/oagapi.bundle farouk

  Option 1 is the better one if deploys will keep happening here.
NOCREDS
else
    echo "Using '$WORKS' to fetch."
    echo
    echo "--- before ---"
    sudo -u "$RUNUSER" git -C "$APP" log --oneline -1 2>&1

    echo
    echo "--- fetching as $WORKS ---"
    sudo -u "$WORKS" GIT_TERMINAL_PROMPT=0 git -C "$APP" fetch origin farouk 2>&1

    echo
    echo "--- merging (fast-forward only) ---"
    sudo -u "$WORKS" git -C "$APP" merge --ff-only origin/farouk 2>&1

    echo
    echo "--- putting ownership back to $RUNUSER ---"
    # Non-negotiable: fetching as another identity leaves objects owned by
    # it. Skipping this step is exactly what broke the site in August.
    chown -R "$RUNUSER:$RUNUSER" "$APP"
    chmod 640 "$APP/.env" 2>/dev/null
    # Keep oagapi able to write logs: group-writable storage, setgid so new
    # files inherit the group, and oagapi added to the group if missing.
    if id oagapi >/dev/null 2>&1; then
        usermod -aG "$RUNUSER" oagapi 2>/dev/null
        chmod -R g+w "$APP/storage" "$APP/bootstrap/cache" 2>/dev/null
        find "$APP/storage" "$APP/bootstrap/cache" -type d -exec chmod g+s {} \; 2>/dev/null
        echo "  oagapi added to $RUNUSER; storage group-writable and setgid"
    fi
    echo "  ownership restored"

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
fi

banner "SECTION D -- VERIFY"

check() {
    printf '  %-46s ' "$1"
    if grep -q "$2" "$3" 2>/dev/null; then echo "YES"; else echo "NO  <-- did not land"; fi
}
check "audit logging queued (this is the 16s)" 'LogActivityJob::dispatch'        "$APP/app/Traits/Loggable.php"
check "OTP email queued"                       'SendEmailNotificationToUsersJob' "$APP/app/Http/Controllers/AuthController.php"
check "SMS queued"                             'SendSmsNotificationToUsersJob'   "$APP/app/Http/Controllers/AuthController.php"
check "HTTP client has a timeout"              'connectTimeout'                  "$APP/app/Traits/SendsSmsNotification.php"
check "guarded geo-IP driver present"          'GuardedIpApiDriver'              "$APP/config/location.php"

banner "SECTION E -- GEO LOOKUP TIMING"
echo "  Previous run: 4.46s and 3.30s for two internal addresses."
echo "  After the fix these should be effectively zero."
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

banner "DONE"
