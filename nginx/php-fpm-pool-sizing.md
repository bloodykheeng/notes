# PHP-FPM pool too small: "server took too long", "unreachable" at busy times

Found on NICE, 9 Dec 2026 (Ubuntu, nginx, PHP 8.4, one `www` pool serving **both** the production and the dev
Laravel API). Applies to any Laravel/PHP app behind nginx + PHP-FPM.

## The symptom

Phones and browsers time out or say "server unreachable" at the busiest moments (mornings, when reps sync), while
the server's CPU and memory look fine and the app works when quiet. Before blaming the network, read the PHP-FPM log:

```bash
grep -i max_children /var/log/php8.4-fpm.log | tail
# WARNING: [pool www] server reached pm.max_children setting (5), consider raising it
```

Each line is a moment when every worker was busy and new requests queued in nginx until they timed out. NICE had
two that day (07:39 and 09:20 UTC), each matching a burst of complaints.

## Why: the package default

Ubuntu/Debian's `/etc/php/<v>/fpm/pool.d/www.conf` ships with `pm = dynamic`, `pm.max_children = 5`,
`pm.start_servers = 2`, `pm.min_spare_servers = 1`, `pm.max_spare_servers = 3`: five requests at once for the whole
server. Nobody had changed it since the install. A field app syncing from dozens of phones, plus the dashboard,
plus a second (dev) API on the same pool, needs more.

## Sizing it: measure, then divide

```bash
nproc; free -m                                   # cores, RAM (look at "available")
ps -ylC php-fpm8.4 --sort:rss | awk 'NR>1 {s+=$8; n++} END {print n " workers, avg " s/n/1024 " MB"}'
mysql -e "SHOW VARIABLES LIKE 'max_connections'" # every busy worker may hold a DB connection
```

`max_children` = the memory you can give PHP / the average worker size, leaving room for MySQL, Node (pm2), queue
workers and the OS. NICE: workers ~55 MB, 6 cores, 16 GB (13.5 GB available) gave **30**:

```ini
pm = dynamic
pm.max_children = 30
pm.start_servers = 6
pm.min_spare_servers = 4
pm.max_spare_servers = 10
pm.max_requests = 500
```

## What the change costs (its implications)

| | NICE's numbers |
| --- | --- |
| **Memory**, worst case: `max_children` x worker size | 30 x 55 MB = about 1.7 GB of 13.5 GB available. Idle, only the spare workers (4 to 10) stay up: about 0.2 to 0.6 GB |
| **CPU**: more workers than cores do not run faster; they wait their turn | Most API requests wait on MySQL and the network, not the CPU, so 30 on 6 cores is fine. A burst of heavy reports would slow each other, not fail |
| **Database connections**: up to one per busy worker, per pool | Up to 30. MySQL's default `max_connections` is 151; NICE's own value was not read on 09/12, so check it, adding queue workers and any other pool |
| **`pm.max_requests = 500`**: each worker restarts after 500 requests | Stops a slow memory leak growing a worker for ever; costs nothing visible |
| **One pool for two apps** | Dev traffic still uses production's workers. Better later: a pool per app (own socket and user), so a test run can never starve production |

## Changing it safely (no dropped requests)

```bash
mkdir -p /root/db-backups
cp /etc/php/8.4/fpm/pool.d/www.conf /root/db-backups/www.conf.before-max-children-$(date +%F-%H%M)
nano /etc/php/8.4/fpm/pool.d/www.conf      # the five pm.* lines above
php-fpm8.4 -t                               # must say "test is successful"
systemctl reload php8.4-fpm                 # reload, not restart: running requests finish
curl -s -o /dev/null -w "%{http_code}\n" https://<api>/api/<a public route>   # each app on the pool
```

To undo: copy the backup back over `www.conf`, `php-fpm8.4 -t`, `systemctl reload php8.4-fpm`.

Afterwards, keep watching the same `grep max_children` line: if it appears again, measure again before raising
further (the limit is then memory, or slow requests that should be made faster).
