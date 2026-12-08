#!/usr/bin/env bash
# Patch-level audit for the CFP box. COMPLETELY READ-ONLY -- installs
# nothing, changes nothing, restarts nothing. Safe to run any time.
#
# This is the "2.1 read the server" + "2.2 break-in check" step of
#   security/php-node-security-patch.md
# DO THE PATCHING FROM THAT DOC, not from here: it already carries the
# Alpha (3 Nov 2026) and PPDA (7 Dec 2026) lessons, including the pm2
# trap that took both PPDA sites down for ten minutes.
#
# Checks PHP and Node against the known-exploited 2026 advisories, plus
# pending distro security updates.
#
# Run:  sudo bash /root/audit-cfp-patches.sh

set -uo pipefail

# --- PHP thresholds (verify at https://www.php.net/ChangeLog-8.php) -----
# PHP2Shell CVE-2026-109618 / CVE-2026-109619: unauthenticated RCE,
#   CVSS 9.2, listed in CISA KEV (exploited in the wild).
#   Fixed in 8.2.35 / 8.3.36 / 8.4.27 / 8.5.12
# phpAfterShell CVE-2026-126714: session-handling flaw, file-backed sessions.
#   Reported fixed in 8.2.36 / 8.3.37 / 8.4.28 / 8.5.13
PHP2SHELL_82=8.2.35; PHP2SHELL_83=8.3.36; PHP2SHELL_84=8.4.27
AFTERSHELL_82=8.2.36; AFTERSHELL_83=8.3.37; AFTERSHELL_84=8.4.28

hr() { printf '%s\n' "----------------------------------------------------------"; }

echo "=========================================================="
echo " CFP PATCH AUDIT   $(date '+%F %T')   $(hostname)"
echo "=========================================================="

echo
echo "================ OS ================"
. /etc/os-release 2>/dev/null
echo "  $PRETTY_NAME"
echo "  kernel: $(uname -r)"
if [ -f /var/run/reboot-required ]; then
    echo "  REBOOT REQUIRED (a patched kernel/library is installed but not live)"
    cat /var/run/reboot-required.pkgs 2>/dev/null | sed 's/^/    /'
else
    echo "  no reboot pending"
fi

check_php() {
    local bin="$1" label="$2"
    command -v "$bin" >/dev/null 2>&1 || return 0
    local v series t1 t2
    v=$("$bin" -r 'echo PHP_VERSION;' 2>/dev/null)
    [ -z "$v" ] && return 0
    series=$(echo "$v" | cut -d. -f1,2)
    case "$series" in
        8.2) t1=$PHP2SHELL_82; t2=$AFTERSHELL_82 ;;
        8.3) t1=$PHP2SHELL_83; t2=$AFTERSHELL_83 ;;
        8.4) t1=$PHP2SHELL_84; t2=$AFTERSHELL_84 ;;
        *)   t1=""; t2="" ;;
    esac
    hr
    printf '  %-12s %s\n' "$label" "$v"
    if [ -z "$t1" ]; then
        echo "    series $series not in the threshold table -- check php.net manually"
        return 0
    fi
    if dpkg --compare-versions "$v" ge "$t1"; then
        echo "    PHP2Shell (RCE, exploited in wild) : PATCHED  (>= $t1)"
    else
        echo "    PHP2Shell (RCE, exploited in wild) : *** VULNERABLE *** needs >= $t1"
    fi
    if dpkg --compare-versions "$v" ge "$t2"; then
        echo "    phpAfterShell (sessions)           : PATCHED  (>= $t2)"
    else
        echo "    phpAfterShell (sessions)           : BEHIND -- needs >= $t2"
    fi
}

echo
echo "================ PHP ================"
echo "  NOTE: Debian/Ubuntu sometimes backport fixes without bumping the"
echo "  upstream version, so a 'VULNERABLE' line can be a false alarm."
echo "  The package changelog below is the authority."
check_php php      "php (cli)"
check_php php8.2   "php8.2"
check_php php8.3   "php8.3"
check_php php8.4   "php8.4"
hr

echo
echo "  --- which FPM socket does the API actually use? ---"
grep -rhRoE 'fastcgi_pass[[:space:]]+unix:[^;]+' /etc/nginx/sites-enabled/ 2>/dev/null | sort -u | sed 's/^/    /'
echo "    (that is the version that matters most -- it runs the app)"

echo
echo "  --- installed php packages ---"
dpkg -l | awk '/^ii.*php/ {printf "    %-34s %s\n", $2, $3}' | head -40

echo
echo "  --- package origin (PPA vs distro) ---"
apt-cache policy php8.2-fpm php8.3-fpm 2>/dev/null | grep -E '^\S|500 http' | head -20 | sed 's/^/    /'

echo
echo "  --- security changelog for the running FPM package ---"
for p in php8.2-fpm php8.3-fpm; do
    dpkg -l "$p" >/dev/null 2>&1 || continue
    echo "    $p:"
    zcat -f "/usr/share/doc/$p/changelog.Debian.gz" 2>/dev/null | head -12 | sed 's/^/      /' \
        || echo "      changelog unavailable"
done

echo
echo "  !!! PHP 8.2 REACHES END OF LIFE ON 31 DECEMBER 2026 !!!"
echo "  After that date it receives no security fixes at all. php8.3 is"
echo "  already installed on this box and the app requires only ^8.2, so"
echo "  moving the fastcgi_pass socket to php8.3-fpm is the plan."

echo
echo "================ NODE / NPM ================"
if command -v node >/dev/null 2>&1; then
    NV=$(node -v | tr -d 'v')
    NMAJ=$(echo "$NV" | cut -d. -f1)
    echo "  node: v$NV   ($(command -v node))"
    echo "  npm:  $(npm -v 2>/dev/null || echo 'not found')"
    case "$NMAJ" in
        20) echo "  *** Node 20.x went END OF LIFE on 2026-04-30 -- no security fixes. UPGRADE. ***" ;;
        22|24|26) echo "  Node $NMAJ.x is an active release line." ;;
        *)  echo "  Node $NMAJ.x -- check support status at nodejs.org/en/about/previous-releases" ;;
    esac
    echo
    echo "  Node shipped a security release for 22.x / 24.x / 26.x on"
    echo "  2026-12-09, highest severity HIGH. Compare the version above"
    echo "  against nodejs.org/en/blog/vulnerability/december-2026-security-releases"
    echo "  apt source: $(apt-cache policy nodejs 2>/dev/null | grep -m1 '500 http' | awk '{print $2}')"
else
    echo "  node not on root's PATH -- it may be installed per-user or via nvm."
    echo "  try:  sudo -u cfpwebapp bash -lc 'node -v'"
fi

echo
echo "================ OTHER EXPOSED SERVICES ================"
printf '  %-10s %s\n' "nginx"   "$(nginx -v 2>&1 | sed 's/.*nginx\///')"
printf '  %-10s %s\n' "openssl" "$(openssl version 2>/dev/null)"
printf '  %-10s %s\n' "mysql"   "$(mysql --version 2>/dev/null | sed 's/.*Distrib //;s/,.*//')"
printf '  %-10s %s\n' "openssh" "$(sshd -V 2>&1 | head -1)"

echo
echo "================ PENDING SECURITY UPDATES ================"
echo "  (this runs apt update, which only refreshes the package index)"
apt-get update -qq 2>/dev/null
UPG=$(apt list --upgradable 2>/dev/null | grep -v '^Listing')
if [ -z "$UPG" ]; then
    echo "  nothing to upgrade -- fully patched against configured repos"
else
    echo "$UPG" | sed 's/^/  /'
    echo
    echo "  --- of those, security updates ---"
    echo "$UPG" | grep -iE 'security' | sed 's/^/  /' || echo "  none flagged security"
fi

echo
echo "  --- Ubuntu Pro security status (if available) ---"
if command -v pro >/dev/null 2>&1; then
    pro security-status 2>/dev/null | head -25 | sed 's/^/  /'
else
    echo "  'pro' not installed"
fi

echo
echo "  --- unattended-upgrades ---"
echo "  service: $(systemctl is-active unattended-upgrades 2>/dev/null || echo 'not-found')"
grep -rhs 'Unattended-Upgrade\|APT::Periodic' /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null | sed 's/^/  /' \
    || echo "  20auto-upgrades not configured -- automatic security patching is OFF"

echo "================ BREAK-IN CHECK ================"
echo "  PHP2Shell is exploited in the wild and needs no login, so if this"
echo "  box ran an unpatched PHP after 2026-10-19 it was reachable."
echo "  Run this BEFORE any git pull -- a pull rewrites file dates and"
echo "  hides exactly what this looks for."
SINCE=2026-10-19
APPS="/var/www/oagapi"
WEBS=$(find /var/www -maxdepth 1 -mindepth 1 -type d ! -name oagapi 2>/dev/null | tr '\n' ' ')
echo "  api:   $APPS"
echo "  front: $WEBS"

echo
echo "  --- PHP changed since $SINCE (outside vendor and caches) ---"
for d in $APPS; do
    find "$d" -name '*.php' -newermt "$SINCE" \
        -not -path '*/vendor/*' -not -path '*/storage/framework/*' 2>/dev/null
done | head -40 | sed 's/^/    /'
echo "    (your own deploys appear here -- fine ONLY if git status below is clean)"

echo
echo "  --- PHP where uploads and public files live (should be NOTHING) ---"
for d in $APPS; do
    find "$d/storage/app" "$d/public" -name '*.ph*' ! -path '*/public/index.php' 2>/dev/null
done | head -20 | sed 's/^/    /'

echo
echo "  --- files edited or added outside git (should be NOTHING) ---"
for d in $APPS $WEBS; do
    [ -d "$d/.git" ] || continue
    echo "    -- $d"
    git -c safe.directory="$d" -C "$d" status --short --untracked-files=all 2>/dev/null | head -12 | sed 's/^/      /'
done

echo
echo "  --- crontabs ---"
crontab -l 2>/dev/null | sed 's/^/    /' || echo "    (none for root)"
for u in www-data oagapi cfpwebapp; do
    id "$u" >/dev/null 2>&1 || continue
    echo "    -- $u"
    crontab -u "$u" -l 2>/dev/null | sed 's/^/      /' || echo "      (none)"
done
ls -la /etc/cron.d 2>/dev/null | sed 's/^/    /'

echo
echo "  --- www-data processes that are not php-fpm/artisan/nginx ---"
ps -u www-data -o pid,etime,cmd 2>/dev/null | grep -vE 'php-fpm|artisan|nginx|grep|CMD' | sed 's/^/    /' || echo "    none"

echo
echo "  --- listening ports ---"
ss -ltnp 2>/dev/null | sed 's/^/    /'

echo
echo "  --- SSH logins since $SINCE ---"
journalctl -u ssh -u sshd --since "$SINCE" --no-pager 2>/dev/null \
    | grep Accepted | awk '{print $1,$2,$3,$9,$11}' | tail -15 | sed 's/^/    /' \
    || echo "    (journal unavailable)"
echo "  --- failed password attempts since $SINCE ---"
echo -n "    count: "
journalctl -u ssh -u sshd --since "$SINCE" --no-pager 2>/dev/null | grep -c 'Failed password'

echo
echo "  --- firewall ---"
ufw status 2>/dev/null | head -12 | sed 's/^/    /'

echo
echo "  --- fail2ban ---"
fail2ban-client status 2>/dev/null | sed 's/^/    /' || echo "    fail2ban-client unavailable"

echo
echo "=========================================================="
echo " END OF AUDIT -- nothing was changed."
echo
echo " Next: patch using security/php-node-security-patch.md sections 2.3"
echo " (PHP) and 2.4 (Node) in the coding-notes repo. Do NOT run"
echo " 'pm2 update' from a script -- that is what took both PPDA sites"
echo " down for ten minutes on 7 Dec 2026."
echo "=========================================================="
