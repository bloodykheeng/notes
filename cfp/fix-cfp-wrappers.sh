#!/usr/bin/env bash
# Repair the /usr/local/sbin/oag-* wrapper scripts on the CFP box.
#
# Why: the wrappers were templated for an Apache host, but this box has run
# nginx since 2026-08-25. Consequences:
#   * oag-web-health has been dead since August -- `set -euo pipefail` plus
#     `apache2ctl configtest` (command not found) aborts it on line 5, so the
#     curl health check below it has never once run.
#   * oag-web-restart has no nginx target at all, so a web admin cannot
#     reload nginx without full root.
#
# This script does NOT touch /etc/sudoers or /etc/sudoers.d -- it only prints
# the current rules so they can be reviewed. Widening sudo needs sign-off.
#
# Run:  sudo bash /root/fix-cfp-wrappers.sh

set -uo pipefail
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
