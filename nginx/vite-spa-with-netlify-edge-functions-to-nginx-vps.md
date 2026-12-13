# Move a Vite / React site (with Netlify edge functions, Sanity) from Netlify to your own Nginx VPS

A client's marketing website was built by someone else as a single-page app (React + Vite, content in a headless
CMS such as Sanity, the CMS Studio built into the site at `/studio`) and hosted on Netlify. The client wants it on
their own VPS, next to their app. This is the recipe, from the move of Alpha's website in Dec 2026 (the worked
example: Alpha workspace `deploy/website/` and `alpha-fund-laravel/docs/deployment.md` §8).

The hard part is not the static files (Nginx serves `dist/`). It is the **Netlify edge functions**: on Netlify
they put each page's title, description and preview image into the HTML (so a link shared on WhatsApp, LinkedIn,
Facebook or X shows a proper preview; those apps do not run JavaScript) and build `/sitemap.xml` from the CMS. On
a VPS a small Node process does the same, **importing the developer's own edge code unchanged**.

Example names below: site `example.com`, test copy `testsite.example.com`, VPS `203.0.113.10`, pm2
`website_test` on port 3100 and `website_prod` on 3101. Replace them.

How we work: [../ai-agents/deploy-with-an-ai-agent.md](../ai-agents/deploy-with-an-ai-agent.md) (the agent writes
blocks, I paste them on the server and paste the output back; no Ctrl+C before pasting; long steps get a `timeout`).

---

## 1. Read the site before anything (read-only)

Clone it on your PC and find everything Netlify does for it:

```bash
git clone https://github.com/<owner>/<site>.git && cd <site>
cat netlify.toml                      # [build], [[edge_functions]] path -> function, [[redirects]], [[headers]]
ls netlify/edge-functions src/edge 2>/dev/null; cat public/_redirects public/_headers 2>/dev/null
grep -rnE "Deno\.|Netlify\.|from ['\"]https?:|context\.(geo|ip|cookies|site)" netlify src/edge 2>/dev/null
grep -rnE "import\.meta\.env|process\.env" src | grep -v node_modules | head    # env vars the build needs
grep -rniE "formsubmit|netlify-form|data-netlify" src | head                     # how the contact form sends
curl -sI https://example.com/ | grep -iE "strict-transport|server"              # HSTS? (matters at cutover)
curl -sI https://www.example.com/about | grep -iE "^(HTTP|location)"            # www -> apex? keep it the same
curl -s  https://example.com/robots.txt
```

What to write down:

| Look for | Why |
| --- | --- |
| Each edge function: its path pattern and what it returns | The Node process must do the same jobs on the same paths |
| `Deno.*`, `Netlify.env`, `https://` imports, `context.geo` | Those need a shim in the adapter; plain `Request` / `Response` + `context.next()` need nothing |
| `[[redirects]]` / `_redirects` / `_headers` | Become Nginx `return 301` / `add_header` lines |
| Env vars | Usually none for a Sanity site (project id and dataset are in the code); if any, put them in the build shell |
| The contact form | Netlify Forms will NOT work off Netlify; FormSubmit, Formspree and the like keep working (see 9) |
| HSTS on the live site | If present, the production certificate must exist **before** the DNS switch (section 7) |

## 2. How to do the edge jobs: the choice

| Option | Verdict |
| --- | --- |
| **A small Node process that imports the edge files unchanged** (this note) | Recommended. Same previews and sitemap as Netlify, nothing for the developer to change, their future edits arrive with `git pull` |
| Prerender every page at build time | Needs a rebuild on every CMS publish (a webhook to the server); stale between |
| Drop the edge functions | Google still indexes (it runs JavaScript), but every shared link shows the home page's preview and there is no sitemap |
| Rewrite in Next.js / SSR | A rebuild of someone else's site; not ours to do |

Why "unchanged" works: Netlify edge functions are web-standard `(request, context) => Response`. **Node 22.18+ (and
24) run `.ts` files directly by stripping the types**, so Node can `import()` them as they are, and Node 18+ has
`Request`, `Response` and `fetch` built in. The adapter only turns Node's `http` request into a `Request` and back.

## 3. The adapter: `server.mjs`

One file, outside the site's clone (`/var/www/website-server/server.mjs`), shared by the test and production
copies; each pm2 process gets its own `SITE_DIR` and `PORT`. Change the two imports to the site's functions (here:
`handleSeoMeta(request, context)` from `src/edge/seoMeta.ts`, `handleSitemap()` from `src/edge/sitemap.ts`; read
their exports first).

```js
// The website's Netlify edge jobs, run by Node on the VPS. Nginx sends here: /sitemap.xml and every page route
// that is not a file in dist/. Env: SITE_DIR = the site's clone (src/edge + dist), PORT (127.0.0.1 only).
import http from 'node:http';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const SITE_DIR = process.env.SITE_DIR;
const PORT = Number(process.env.PORT);
if (!SITE_DIR || !PORT) {
  console.error('Set SITE_DIR (the site clone) and PORT.');
  process.exit(1);
}

const edge = (file) => import(pathToFileURL(path.join(SITE_DIR, 'src/edge', file)).href);
const { handleSeoMeta } = await edge('seoMeta.ts');
const { handleSitemap } = await edge('sitemap.ts');

// What context.next() returns on Netlify: the built page shell. Read per request (a new build replaces it).
const shell = async () =>
  new Response(await readFile(path.join(SITE_DIR, 'dist/index.html')), {
    status: 200,
    headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-cache' },
  });

const send = async (res, response, method) => {
  const headers = Object.fromEntries(response.headers);
  const body = method === 'HEAD' || !response.body ? null : Buffer.from(await response.arrayBuffer());
  res.writeHead(response.status, headers);
  res.end(body);
};

http
  .createServer(async (req, res) => {
    const method = req.method ?? 'GET';
    try {
      if (method !== 'GET' && method !== 'HEAD') {
        res.writeHead(405, { allow: 'GET, HEAD' });
        res.end();
        return;
      }
      const url = new URL(req.url ?? '/', `https://${req.headers.host ?? 'example.com'}`);
      if (url.pathname === '/sitemap.xml') {
        await send(res, await handleSitemap(), method);
        return;
      }
      const request = new Request(url, { method, headers: req.headers });
      await send(res, await handleSeoMeta(request, { next: shell }), method);
    } catch (error) {
      // Never a broken page: the worst case is the plain shell with the generic preview.
      console.error(new Date().toISOString(), req.url, error);
      try {
        await send(res, await shell(), method);
      } catch {
        res.writeHead(500);
        res.end();
      }
    }
  })
  .listen(PORT, '127.0.0.1', () => console.log(`website server on 127.0.0.1:${PORT}, site ${SITE_DIR}`));
```

If the edge code uses `Netlify.env.get('X')`, define `globalThis.Netlify = { env: { get: (k) => process.env[k] } }`
before the imports; for `Deno.env` the same with `globalThis.Deno`. `https://` imports do not load in Node: ask the
developer to use an npm package instead.

**Node's type stripping refuses** (the process stops at start, `pm2 logs`): `enum`, `namespace`, constructor
parameter properties (`constructor(private x)`), and needs relative imports written with `.ts` (`'./sanity.ts'`)
and type-only imports marked `import type`. Netlify (Deno) is happy with all of these, so check them before
choosing this route, and ask the developer to keep `src/edge` to plain type annotations.

## 4. Test it on your PC first

```bash
npm ci && npm run build                      # dist/ (and dist/studio for an embedded Sanity Studio)
SITE_DIR="$PWD" PORT=3199 node /path/to/server.mjs &
curl -s http://127.0.0.1:3199/about | grep -o '<title>[^<]*'
curl -s https://example.com/about    | grep -o '<title>[^<]*'          # must be the same
curl -s http://127.0.0.1:3199/sitemap.xml | grep -c '<loc>'; curl -s https://example.com/sitemap.xml | grep -c '<loc>'
curl -s http://127.0.0.1:3199/news/<an-article> | grep -oE 'og:(title|image)" content="[^"]*'
curl -sI http://127.0.0.1:3199/about | head -1; curl -s -X POST -o /dev/null -w '%{http_code}\n' http://127.0.0.1:3199/
```

Same titles, same sitemap count (a few off can be Netlify's cache: diff the two `<loc>` lists before worrying),
article previews with the CMS image, HEAD 200, POST 405. Then stop it (by its pid).

## 5. DNS for the test copy

An `A` record `testsite` -> the VPS IP, TTL 30 min. Name the test copy like the client's other test hosts
(`testinvest` -> `testsite`).

**Know what the test copy tests.** It reads the **same CMS content** as the live site (one Sanity dataset, set in
the code), so it tests the hosting (Nginx, the process, previews, certificate), never content. An edit in the test
copy's `/studio` IS a live edit. So never tell the client's staff to "try things" there: they only look and
compare. Once the cutover is done the live site proves the hosting, and the test copy has no job left: delete it
(Alpha did, the same night: the record, folder, pm2 process, vhost, certificate, CORS origin). Make one again only
for a big code change from the developer. (Content testing would need a second dataset: the developer's work.)

Add the test address to the CMS's allowed origins: Sanity: sanity.io/manage > project > API > CORS origins >
`https://testsite.example.com` with **Allow credentials** ticked (without it the Studio cannot sign in). Whoever is
Administrator on the Sanity project does it.

**Squarespace Domains** (also every ex-Google Domains name, name servers `ns-cloud-*.googledomains.com`):

- Do not pass the owner's password around. The owner invites you: Domains > the domain > **Permissions** > Invite
  domain manager > your email. A domain manager edits DNS, with no billing access.
- The invitation arrives by email; **until you accept it, your own Squarespace account shows no domains at all**
  (it looks broken; it is not). Accept, then Domains lists it.
- DNS > DNS Settings: **Custom records** is where you add `A` / `CNAME` / `TXT` (host `testsite`, `_acme-challenge`;
  `@` = the bare domain). The **presets** (Google Workspace mail, Squarespace Domain Connect, Entri / Mailchimp
  DKIM) and MX: leave them alone, the client's email depends on them.
- The TTL is a dropdown per record. A Netlify `www` CNAME is often 4 hrs: lower it to 30 min the day before the cutover.

## 6. On the server: two blocks

Prerequisites: Nginx, certbot with the Nginx plugin, Node 22.18+ (nvm) and pm2, as in
[laravel-nextjs-two-environments-deploy.md](laravel-nextjs-two-environments-deploy.md). The host name already
resolves to the VPS (`nslookup testsite.example.com 8.8.8.8`).

**Block 1: code, build, the process** (a few minutes):

```bash
cd /var/www
git clone https://github.com/<owner>/<site>.git testsite.example.com
cd /var/www/testsite.example.com
node --version                                       # v22.18+ or v24
timeout 900 npm ci && timeout 1200 env CI=1 npm run build
ls -la dist/index.html dist/studio/index.html
git status --short                                   # empty (a Studio install may touch its lock file: git checkout -- it)
mkdir -p /var/www/website-server
cat > /var/www/website-server/server.mjs <<'EOF'
... the file from section 3 ...
EOF
ss -ltnp | grep ':3100' || echo "port 3100 free"
SITE_DIR=/var/www/testsite.example.com PORT=3100 pm2 start /var/www/website-server/server.mjs --name website_test
sleep 5; pm2 status
curl -s http://127.0.0.1:3100/about | grep -o '<title>[^<]*'
curl -s http://127.0.0.1:3100/sitemap.xml | grep -c '<loc>'
pm2 save
```

`env CI=1` stops any tool from halting the build with a question (the Next.js "Upgrade now" menu once took two
sites down: [laravel-nextjs-two-environments-deploy.md](laravel-nextjs-two-environments-deploy.md), Troubleshooting).

**Block 2: Nginx and the certificate**:

```bash
cat > /etc/nginx/sites-available/testsite.example.com <<'EOF'
server {
    listen 80;
    server_name testsite.example.com;
    root /var/www/testsite.example.com/dist;
    index index.html;

    gzip on;
    gzip_types text/css application/javascript application/json image/svg+xml application/xml text/xml;

    # The test copy must never appear in search results.
    add_header X-Robots-Tag "noindex, nofollow" always;

    # Vite's hashed files never change under the same name: cache a year.
    # An add_header inside a location DROPS the server's add_headers, so repeat noindex here.
    location /assets/ {
        try_files $uri =404;
        add_header Cache-Control "public, max-age=31536000, immutable";
        add_header X-Robots-Tag "noindex, nofollow" always;
    }

    # The CMS Studio is its own single-page app in dist/studio.
    location /studio {
        try_files $uri $uri/ /studio/index.html;
    }

    location = /sitemap.xml {
        proxy_pass http://127.0.0.1:3100;
        proxy_set_header Host $host;
    }

    # A real file (images, robots.txt, favicon) as is; every page route to the process.
    location / {
        try_files $uri @pages;
    }

    location @pages {
        proxy_pass http://127.0.0.1:3100;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF
ln -s /etc/nginx/sites-available/testsite.example.com /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
certbot --nginx -d testsite.example.com --redirect --non-interactive
curl -sI https://testsite.example.com/about | head -3
curl -s https://testsite.example.com/about | grep -o '<title>[^<]*'
```

`certbot --nginx --redirect` adds the 443 block, the certificate and the http-to-https redirect, and renews it by
itself. (`--non-interactive` works once the server already has a Let's Encrypt account; on a new server run it
once without, or add `--agree-tos -m <email>`.)

## 7. Checks (from any computer)

```bash
H=https://testsite.example.com
curl -sI http://testsite.example.com/about | grep -iE '^(HTTP|location)'   # 301 to https
curl -sI $H/about | grep -iE '^(HTTP|x-robots)'                   # 200; test copy: noindex
curl -s  $H/about | grep -o '<title>[^<]*'                         # same as the live site
curl -s  $H/ | grep -o '/assets/[^"]*\.js' | head -1               # then curl -sI -H 'Accept-Encoding: gzip' $H<that>
curl -sI $H/studio | grep -iE '^(HTTP|location)'                   # 301 to /studio/
curl -s  $H/studio/structure | grep -o '<title>[^<]*'             # the Studio's title (deep links work)
curl -s  $H/sitemap.xml | grep -c '<loc>'
curl -sI $H/robots.txt | head -1; curl -sI $H/no-such-page | head -1     # 200, 200 (the app draws its own 404)
```

Then a person clicks through it in a browser, signs in to `/studio`, and sends one contact-form message. The client's
staff compare it with the live site before any cutover date is set.

## 8. Cutover (the real domain), with no gap

**If the live site sends HSTS** (Netlify does, a year), a visitor's browser refuses any wrong certificate for the
domain, with no "proceed anyway". So the production certificate is taken **before** the switch, by a DNS
challenge; then visitors go from Netlify to the VPS as their DNS flips, never meeting a bad certificate.

**The day before:**

1. Lower the TTL of the records you will change (`www` CNAME 4 hrs -> 30 min).
2. Block 1 for production: clone into `/var/www/example.com`, build, `website_prod` on **3101**, `pm2 save`.
3. The certificate by DNS. **Do not give the plain `certbot --manual` in a pasted block**: it waits for Enter at
   each TXT value, and any line pasted after it (or a stray newline from the paste) answers the prompt before the
   record exists. At Alpha it failed twice that way (`NXDOMAIN looking up TXT`). Either type it by hand, or (better)
   give certbot a hook that shows each record and waits for the word `done`, so stray Enters do nothing:

   ```bash
   cat > /root/acme-dns-hook.sh <<'EOF'
   #!/bin/bash
   sub="${CERTBOT_DOMAIN%.example.com}"
   if [ "$sub" = "$CERTBOT_DOMAIN" ]; then host="_acme-challenge"; else host="_acme-challenge.$sub"; fi
   { echo; echo " Add TXT  host: $host  value: $CERTBOT_VALIDATION  (TTL 30 min), save, then type done"; } > /dev/tty
   while true; do read -r answer < /dev/tty; [ "$answer" = "done" ] && break; done
   exit 0
   EOF
   chmod 700 /root/acme-dns-hook.sh
   certbot certonly --manual --preferred-challenges dns --manual-auth-hook /root/acme-dns-hook.sh --non-interactive -d example.com -d www.example.com
   ```

   Certbot is the last line of the block. Before the last `done`, check from a PC that the domain's own name server
   answers both: `nslookup -type=TXT _acme-challenge.example.com <one of its NS>` (and `.www`). Let's Encrypt allows
   5 failed validations per name per hour.
4. The production vhost, complete with HTTPS (the certificate exists now): no `X-Robots-Tag`, `www` and `http` 301
   to the bare domain if the live site does that, HSTS like the live site (repeated inside `location /assets/`),
   port 3101. Alpha's: workspace `deploy/website/nginx-production.conf`. Enable it, `nginx -t`, reload. Visitors
   see no change yet. Test it by forcing the address from a PC:

   ```bash
   curl -s --resolve example.com:443:203.0.113.10 https://example.com/about | grep -o '<title>[^<]*'
   curl -sI --resolve www.example.com:443:203.0.113.10 https://www.example.com/about | grep -i location
   ```

**The switch** (a quiet hour):

5. `@` A from Netlify's `75.2.60.5` to the VPS; `www`: delete the CNAME `<site>.netlify.app`, add A `www` -> the
   VPS. Touch nothing else (MX, TXT, presets, the app's hosts).
6. `nslookup example.com 8.8.8.8` and `1.1.1.1`; section 7's checks with `H=https://example.com` (production: no
   noindex; `curl -sI $H | grep -i server` says `nginx`); one contact-form message.
7. A manual certificate cannot renew. Once DNS points here, move it to the Nginx method, then prove renewal:

   ```bash
   certbot certonly --nginx --cert-name example.com -d example.com -d www.example.com --force-renewal
   systemctl reload nginx
   certbot renew --dry-run
   ```

   Then delete the two `_acme-challenge` TXT records.

**Rollback:** keep the Netlify site running a week. Rolling back = the two old records (`@` A `75.2.60.5`, `www`
CNAME `<site>.netlify.app`). Nothing to undo on the VPS. After the week the developer may switch Netlify off.

### The simple way (what Alpha did, at midnight before launch)

Switch DNS first, then take the certificate. The cost: a few minutes in which https to the new IP shows another
site's certificate (with HSTS a returning visitor cannot click past it). Fine for a site nobody visits at that
hour; at Alpha every resolver (Google, Cloudflare, the domain's own) answered the VPS within a minute, and Let's
Encrypt asks the domain's own name servers, so it does not wait for TTLs.

1. Block 1 for production (as above). The final vhost names a certificate that does not exist yet, so it cannot be
   enabled first (`nginx -t`: `cannot load certificate`; if that happens, remove its `sites-enabled` link at once,
   or the next reload of any site fails, certbot's renewals included). Instead an http-only one:

   ```bash
   cat > /etc/nginx/sites-available/example.com <<'EOF'
   server {
       listen 80;
       server_name example.com www.example.com;
       root /var/www/example.com/dist;
       index index.html;
       location /studio { try_files $uri $uri/ /studio/index.html; }
       location = /sitemap.xml { proxy_pass http://127.0.0.1:3101; proxy_set_header Host $host; }
       location / { try_files $uri @pages; }
       location @pages { proxy_pass http://127.0.0.1:3101; proxy_set_header Host $host; }
   }
   EOF
   ln -sf /etc/nginx/sites-available/example.com /etc/nginx/sites-enabled/example.com
   nginx -t && systemctl reload nginx
   ```

2. Switch the two records (step 5 above). Check: `nslookup example.com <its NS>`, `8.8.8.8`, `1.1.1.1`.
3. The certificate (Nginx method, renews by itself, leaves the config alone), then the final vhost over the
   temporary one, then prove renewal:

   ```bash
   certbot certonly --nginx -d example.com -d www.example.com --non-interactive && cp /root/example.com.final.conf /etc/nginx/sites-available/example.com && nginx -t && systemctl reload nginx
   certbot renew --cert-name example.com --dry-run
   ```

   (`/root/example.com.final.conf` = the final vhost, saved there beforehand.) Then section 7's checks.

## 9. Gotchas

| Symptom | Cause / fix |
| --- | --- |
| Studio: sign-in loops, or pages have no content on the new address | The address is not in the CMS's CORS origins (Sanity: with **Allow credentials**) |
| Contact form silent | Netlify Forms only work on Netlify. FormSubmit keeps working but may ask the receiving mailbox to confirm the first message from a new address once: someone must click it |
| `pm2 status`: errored, logs say `ERR_UNSUPPORTED_TYPESCRIPT_SYNTAX` (or `ERR_MODULE_NOT_FOUND`) in `src/edge` | The developer used `enum`, `namespace` or parameter properties (or a relative import without `.ts`): section 3 |
| `does not provide an export named ...` | A type imported without `import type` |
| Assets lose the noindex (test) or HSTS (prod) header | `add_header` in a `location` replaces the server's ones: repeat it |
| `/studio/<deep link>` gives 404 or the site's page | The `location /studio` block with `try_files ... /studio/index.html` is missing |
| `git pull` refuses: local changes in `studio/package-lock.json` | The Studio's install rewrote it: `git checkout -- studio/package-lock.json`, pull again |
| Your Squarespace account shows no domains | The domain-manager invitation is not accepted yet (it is in your email) |
| The test copy shows up in Google | Missing `X-Robots-Tag: noindex` (a `robots.txt` Disallow alone does not keep known URLs out) |
| The build hangs on a question / a site goes down after a build "succeeded" | Build with `env CI=1` and a `timeout`; never answer an upgrade menu on a server |
| `certbot --manual`: `NXDOMAIN looking up TXT for _acme-challenge...` straight away | Pasted lines answered its Enter prompts before the records existed: the hook in section 8, or type it by hand |
| `nginx -t`: `cannot load certificate ".../live/<domain>/fullchain.pem"` | A vhost that names a certificate not issued yet was enabled. Remove its `sites-enabled` link now; take the certificate first (section 8) |
| The client's staff "tested" in the test copy's Studio and the live site changed | One CMS dataset for both: the test copy tests hosting only (section 5) |
| `http://www...` takes two hops | Port 80 sends `www` to `https://www`, which sends it to the bare domain: harmless; a single hop needs `return 301 https://example.com$request_uri` in the port-80 block for both names |

## 10. Updating later

A CMS edit needs nothing (the site reads the CMS live). A code change from the developer (on a test copy first
if one exists, same block with its folder and process):

```bash
cd /var/www/example.com && git pull
timeout 900 npm ci && timeout 1200 env CI=1 npm run build && pm2 restart website_prod
git status --short
```

Changing `server.mjs`: edit the copy kept in the client's repo, commit, paste it on the server,
`pm2 restart website_test website_prod`. Leave in the client's repo: the adapter, copies of both vhosts, and a
deploy-guide section with the table (address, folder, pm2 name, port, indexed or not), the update block and the
cutover steps; record the cutover date there.
