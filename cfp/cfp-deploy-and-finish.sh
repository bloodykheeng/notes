#!/usr/bin/env bash
# =====================================================================
#  CFP: deploy the queueing fix, unblock apt, extend the wrappers
#
#    A. DEPLOY            pull, rebuild config cache, restart workers
#    B. VERIFY            confirm the new code is live and jobs flow
#    C. APT UNBLOCK       acknowledge the PPA label change (no install)
#    D. SUDOERS           add oag-web-config and sudoedit for .env
#
#  Section C does NOT install anything -- it only lets apt see the
#  packages again, so the upgrade stays a scheduled decision.
#
#  Section D writes a NEW sudoers file and validates it with visudo
#  BEFORE putting it in place. A bad sudoers file can lock everyone
#  out, so it is staged in /tmp, checked, and only then installed. To
#  undo it: rm /etc/sudoers.d/cfpf-webadmin-v4
#
#  Run:  sudo bash /root/cfp-deploy-and-finish.sh
# =====================================================================

set -uo pipefail

APP=/var/www/oagapi
OWNER=$(stat -c %U "$APP/storage/logs" 2>/dev/null || echo www-data)

banner() {
    echo
    echo "######################################################################"
    echo "#  $1"
    echo "######################################################################"
}

banner "SECTION A -- DEPLOY"

echo "running as: $OWNER   (never root: a root pull leaves root-owned files)"
echo
echo "--- commit currently deployed ---"
sudo -u "$OWNER" git -C "$APP" log --oneline -1 2>&1
echo
echo "--- pulling ---"
sudo -u "$OWNER" git -C "$APP" pull 2>&1
echo
echo "--- commit now deployed ---"
sudo -u "$OWNER" git -C "$APP" log --oneline -1 2>&1

echo
echo "--- rebuilding config cache ---"
sudo -u "$OWNER" php "$APP/artisan" config:cache 2>&1

echo
echo "--- restarting queue workers (they hold old code in memory) ---"
supervisorctl restart cfpapi-worker:* 2>&1
sleep 3
supervisorctl status 2>&1 | sed 's/^/  /'

banner "SECTION B -- VERIFY THE FIX IS LIVE"

echo "--- is the SMS call queued rather than inline? ---"
if grep -q 'SendSmsNotificationToUsersJob::dispatch' "$APP/app/Http/Controllers/AuthController.php"; then
    echo "  YES  - AuthController dispatches the SMS job"
else
    echo "  NO   - still inline. The pull did not land."
fi

echo "--- is the OTP email queued? ---"
if grep -q 'SendEmailNotificationToUsersJob::dispatch' "$APP/app/Http/Controllers/AuthController.php"; then
    echo "  YES  - AuthController dispatches the mail job"
else
    echo "  NO   - still inline. The pull did not land."
fi

echo "--- is audit logging queued? (this was the 16 seconds) ---"
if grep -q 'LogActivityJob::dispatch' "$APP/app/Traits/Loggable.php"; then
    echo "  YES  - Loggable dispatches LogActivityJob"
else
    echo "  NO   - logActivity still does a geo-IP lookup inline."
fi

echo "--- is the geo-IP driver guarded and are fallbacks off? ---"
if [ -f "$APP/config/location.php" ]; then
    grep -nE "'driver'|'fallbacks'" "$APP/config/location.php" | sed 's/^/  /'
else
    echo "  NO config/location.php - the package's 4 fallback drivers are live,"
    echo "  so every audit log makes 5 blocking HTTP calls."
fi

echo "--- does the HTTP client have a timeout? ---"
grep -n 'connectTimeout\|->timeout(' "$APP/app/Traits/SendsSmsNotification.php" 2>/dev/null | sed 's/^/  /' \
    || echo "  NOT FOUND - old code still in place"

echo
echo "--- can this box even reach the geo-IP provider? ---"
echo -n "  ip-api.com: "
curl -s -o /dev/null -w '%{http_code} in %{time_total}s\n' --max-time 12 http://ip-api.com/json/8.8.8.8 2>/dev/null \
    || echo "unreachable (this is why the inline lookups hung)"

echo "--- queue depth right now (should be 0 or draining) ---"
sudo -u "$OWNER" php "$APP/artisan" queue:monitor database:default 2>&1 | sed 's/^/  /'

echo
echo "  Now log in from the dashboard. If it is still slow, the time is"
echo "  NOT in the mail or SMS path and we need a different measurement."

banner "SECTION C -- UNBLOCK APT (no packages installed)"

echo "--- before ---"
apt-cache policy php8.2-fpm 2>/dev/null | grep -E 'Installed|Candidate' | sed 's/^/  /'

echo
echo "--- acknowledging the repository label change ---"
apt-get update --allow-releaseinfo-change 2>&1 | tail -15 | sed 's/^/  /'

echo
echo "--- after ---"
for p in php8.2-fpm php8.2-cli php8.3-fpm php8.3-cli; do
    dpkg -l "$p" >/dev/null 2>&1 || continue
    printf '  %-14s ' "$p"
    apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/ {print $2}'
done
echo
echo "  Candidate should now be >= 8.2.35 / >= 8.3.36."
echo "  NOTHING HAS BEEN INSTALLED. Patch in a planned window using"
echo "  security/php-node-security-patch.md section 2.3."

banner "SECTION D -- SUDOERS"

STAMP=$(date +%F-%H%M)
NEWFILE=/etc/sudoers.d/cfpf-webadmin-v4
STAGE=/tmp/cfpf-webadmin-v4.$STAMP

echo "--- rules in force now ---"
grep -rn 'oag-\|sudoedit' /etc/sudoers /etc/sudoers.d/ 2>/dev/null | sed 's/^/  /'

if [ -f "$NEWFILE" ]; then
    echo
    echo "  $NEWFILE already exists -- leaving it alone."
    echo "  Remove it first if you want this script to rewrite it."
else
    cat > "$STAGE" <<'SUDOERS'
# Additions for the cfp-webadmins group, December 2026.
# Companion to cfpf-webadmin-v3; that file is not modified.
#
# Rationale:
#   oag-web-config  read-only viewer for nginx configuration. Web admins
#                   could not read /etc/nginx/sites-available at all, which
#                   is how a 0-byte vhost went unnoticed from August to
#                   December 2026 and eventually took the API offline.
#
#   sudoedit .env   lets a web admin change application environment values
#                   without full root. sudoedit copies the file out, edits
#                   it as the invoking user, and copies it back preserving
#                   owner and mode. It cannot be turned into a general root
#                   shell, and the whole session is logged.
#
# To revoke: rm /etc/sudoers.d/cfpf-webadmin-v4

%cfp-webadmins ALL=(root) NOPASSWD: /usr/local/sbin/oag-web-config
%cfp-webadmins ALL=(root) PASSWD:   sudoedit /var/www/oagapi/.env
SUDOERS

    echo
    echo "--- validating BEFORE installing ---"
    if visudo -cf "$STAGE"; then
        install -m 0440 -o root -g root "$STAGE" "$NEWFILE"
        echo "  installed $NEWFILE"
        echo
        echo "--- validating the whole sudoers set ---"
        if visudo -c; then
            echo "  sudoers is valid"
        else
            rm -f "$NEWFILE"
            echo "  WHOLE-SET CHECK FAILED - removed $NEWFILE, nothing changed"
        fi
    else
        echo "  STAGED FILE REJECTED - not installed, nothing changed"
    fi
    rm -f "$STAGE"
fi

echo
echo "--- what cfp-webadmins can run now ---"
grep -rn 'oag-\|sudoedit' /etc/sudoers.d/ 2>/dev/null | sed 's/^/  /'

echo
echo "  Have a web admin confirm with:  sudo -l"
echo "  Then test:  sudo oag-web-config list"
echo "              sudoedit /var/www/oagapi/.env   (then oag-laravel config-cache)"

banner "DONE"
echo "Deployed, apt unblocked, sudoers extended. Nothing was upgraded."
