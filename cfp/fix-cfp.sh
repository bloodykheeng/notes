#!/usr/bin/env bash
# Restore the cfpapidemo.oag.go.ug nginx vhost.
# The file /etc/nginx/sites-available/cfpapidemo.oag.go.ug was truncated to
# 0 bytes on 2026-08-28. nginx kept the old config in memory until it was
# restarted during the PHP 8.3 work, after which requests to the API domain
# fell through to the alphabetically-first vhost (cfp.oag.go.ug, Next.js).
#
# Run:  sudo bash /root/fix-cfp.sh
# Safe: backs up all of /etc/nginx first and rolls back if nginx rejects it.

set -euo pipefail
STAMP=$(date +%F-%H%M)
BK=/root/cfp-backup-$STAMP
mkdir -p "$BK"

echo "===== 1. BACKUP ====="
cp -r /etc/nginx "$BK/nginx"
cp /usr/local/sbin/oag-web-health   "$BK/" 2>/dev/null || true
cp /usr/local/sbin/oag-web-restart  "$BK/" 2>/dev/null || true
echo "backed up to $BK"

echo "===== 2. DETECT CERT ====="
CERT=$(grep -m1 -E "^[[:space:]]*ssl_certificate[[:space:]]" /etc/nginx/sites-available/cfp.oag.go.ug | awk '{print $2}' | tr -d ';')
KEY=$(grep -m1 -E "^[[:space:]]*ssl_certificate_key[[:space:]]" /etc/nginx/sites-available/cfp.oag.go.ug | awk '{print $2}' | tr -d ';')
[ -n "$CERT" ] && [ -f "$CERT" ] || { echo "ABORT: cert not found ($CERT)"; exit 1; }
[ -n "$KEY" ]  && [ -f "$KEY" ]  || { echo "ABORT: key not found ($KEY)"; exit 1; }
echo "cert=$CERT"
echo "key=$KEY"

echo "===== 3. RESTORE API VHOST ====="
cat > /etc/nginx/sites-available/cfpapidemo.oag.go.ug <<NGINXCONF
server {
    listen 80;
    server_name cfpapidemo.oag.go.ug;
    return 301 https://\$host\$request_uri;
}

server {
    listen 443 ssl;
    server_name cfpapidemo.oag.go.ug;
    root /var/www/oagapi/public;
    index index.php;

    ssl_certificate     $CERT;
    ssl_certificate_key $KEY;

    client_max_body_size 50M;

    location / {
        try_files \$uri \$uri/ /index.php?\$query_string;
    }

    location ~ ^/index\.php(/|\$) {
        fastcgi_pass unix:/run/php/php8.2-fpm.sock;
        fastcgi_param SCRIPT_FILENAME \$realpath_root\$fastcgi_script_name;
        include fastcgi_params;
        fastcgi_hide_header X-Powered-By;
        fastcgi_read_timeout 120;
    }

    location ~ /\.(?!well-known).* {
        deny all;
    }
}
NGINXCONF

echo "===== 4. TEST + RELOAD (auto-rollback on failure) ====="
if nginx -t; then
    systemctl reload nginx
    echo "nginx reloaded"
else
    cp "$BK/nginx/sites-available/cfpapidemo.oag.go.ug" /etc/nginx/sites-available/
    echo "CONFIG REJECTED - ROLLED BACK, nothing changed"
    exit 1
fi

echo "===== 5. VERIFY API ====="
echo -n "content-type: "; curl -sI https://cfpapidemo.oag.go.ug/api/login | grep -i "^content-type" || true
echo -n "vary:         "; curl -sI https://cfpapidemo.oag.go.ug/api/login | grep -i "^vary" || true
echo "(want Vary: Origin -- NOT 'Vary: rsc, next-router-...')"
curl -s -i -X OPTIONS -H "Origin: https://cfpdemo.oag.go.ug" -H "Access-Control-Request-Method: GET" \
  https://cfpapidemo.oag.go.ug/api/get-logged-in-user | grep -i "access-control" || echo "NO CORS HEADERS - check laravel.log"

echo "===== DONE - originals in $BK ====="
