# Nginx Hardening Assignment

Three small Flask services (ports 8002, 8003, 8004) run behind Nginx on an AWS EC2 Ubuntu instance. Nginx serves a static frontend and reverse-proxies `/service-a/`, `/service-b/` and `/service-c/`. The goal was to harden the given Nginx setup so that sensitive files, the Nginx version and the backend ports are not exposed.

## Repository layout

| Path | Purpose |
|---|---|
| `services/service-{a,b,c}/app.py` | Flask apps on 8002 / 8003 / 8004. They bind to `127.0.0.1` by default. The `BIND_HOST` env var exists only to reproduce the "before" state. |
| `frontend/build/` | Static frontend plus fake secret/backup files used for testing (`.env`, `db.sql`, `backup.zip`, `config.bak`, `settings.old`, `index.html~`, `.config.swp`). The fake `.git` folder is stored as `dot-git` so Git does not treat it as a nested repo; `setup.sh` renames it back on deploy. |
| `nginx/portal.original.conf` | Given config (baseline for the "before" tests) |
| `nginx/portal.hardened.conf` | Final hardened config, every change commented |
| `tests/run_tests.sh` | Runs all checks (works for before and after) |
| `tests/before.txt`, `tests/after.txt` | Test output before / after hardening |
| `setup.sh` | One-command setup on a fresh Ubuntu machine |

## Setup

```bash
git clone https://github.com/Santoshmehta799/nginx-hardening-assignment.git
cd nginx-hardening-assignment
bash setup.sh
```

`setup.sh` installs Nginx and Flask (in a venv), deploys the frontend and the fake files to `/var/www/app-frontend/build`, starts the three services on `127.0.0.1`, installs the hardened Nginx config and runs the security checks. To re-run the checks: `bash tests/run_tests.sh http://localhost`. To stop the services: `pkill -f "services/service-./app.py"`.

## Problems found in the given config

1. **No rule for dotfiles or backup files.** `/.env`, `/.git/config`, `/db.sql`, `/backup.zip` were served with `200 OK` and their real contents.
2. **`try_files $uri $uri/ /index.html` hides missing files.** Any unknown path returns `200` with the frontend page, so a request for a file that should not exist never gives a real `404`.
3. **Encoded and traversal variants also worked.** `/%2eenv` and `/x/../.env` returned the real `.env`.
4. **Version leak.** The `Server` header and the error pages showed `nginx/1.28.3 (Ubuntu)`.
5. **`/service-a/.env` was only safe by accident.** It returned `404` because Flask has no such route, not because Nginx blocked it.
6. **Nothing keeps the backend ports private.** If an app binds to `0.0.0.0` and the Security Group allows it, `:8002` is reachable directly, bypassing Nginx.
7. **`/.well-known/` must stay reachable** (needed for certificate validation), so a blanket dotfile block would be wrong.

## What I changed and why

| # | Change | Why |
|---|---|---|
| 1 | `server_tokens off;` (server block and `nginx.conf`) | Hides the version in the `Server` header and error pages |
| 2 | `location ~ /\.(?!well-known/) { return 404; }` | Blocks every dotfile or dot-folder (`.env`, `.git`, `.htaccess`...) except `.well-known`. Nginx matches regex locations on the decoded and normalized URI, so `/%2eenv` and `/x/../.env` are caught too. It also applies under `/service-*/`. |
| 3 | `location ~* (\.(bak\|sql\|zip\|old\|swp\|orig\|save\|dump\|tar\|gz)\|~)$ { return 404; }` | Blocks backup, dump and editor-leftover files |
| 4 | `location /.well-known/ { try_files $uri =404; }` | Keeps `.well-known` working and gives a real `404` for missing files there |
| 5 | Services bind to `127.0.0.1` | Ports 8002-8004 are not reachable from outside, so only Nginx can reach them |

I used `404` instead of `403` so the response does not even confirm that a file exists. The SPA fallback (`/index.html`) is kept for normal frontend routes. It is harmless now because blocked paths are handled before it.

## Test results

Run with `tests/run_tests.sh`. The expected result after hardening is `404` for every sensitive path, `200` for `/.well-known/test.txt`, and no version in the `Server` header or error page. `/doesnotexist` still returns `200` because of the intended frontend fallback; it is not a blocked file.

### Before hardening (given config)

```
== curl -I http://localhost/.env
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/.git/config
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/db.sql
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/backup.zip
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/service-a/.env
HTTP/1.1 404 NOT FOUND
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/doesnotexist
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/%2eenv
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl -I http://localhost/.well-known/test.txt
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== curl --path-as-is -I http://localhost/x/../.env
HTTP/1.1 200 OK
Server: nginx/1.28.3 (Ubuntu)
Date: Fri, 18 Dec 2026 16:54:20 GMT
== Server header
Server: nginx/1.28.3 (Ubuntu)
== Error page
<hr><center>nginx/1.28.3 (Ubuntu)</center>
</body>
</html>
```

### After hardening

```
== curl -I http://localhost/.env
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/.git/config
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/db.sql
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/backup.zip
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/service-a/.env
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/doesnotexist
HTTP/1.1 200 OK
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/%2eenv
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl -I http://localhost/.well-known/test.txt
HTTP/1.1 200 OK
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== curl --path-as-is -I http://localhost/x/../.env
HTTP/1.1 404 Not Found
Server: nginx
Date: Fri, 18 Dec 2026 17:00:52 GMT
== Server header
Server: nginx
== Error page
<hr><center>nginx</center>
</body>
</html>
```

## Backend port exposure (8002-8004)

The apps bind to `127.0.0.1` only. Binding in the app itself is the most reliable option: even if a firewall or Security Group is opened by mistake, nothing is listening on the public interface. No Docker is used, so there is no Docker-bypasses-ufw problem.

### Before (app bound to 0.0.0.0, Security Group open), tested from an external machine

```
$ ss -tln | grep -E ":800[234]"      (on the server)
LISTEN 0      128          0.0.0.0:8004      0.0.0.0:*   
LISTEN 0      128          0.0.0.0:8003      0.0.0.0:*   
LISTEN 0      128          0.0.0.0:8002      0.0.0.0:*   

$ curl.exe -I http://<EC2-IP>:8002   (from my laptop, Security Group open)
HTTP/1.1 200 OK
Server: Werkzeug/3.1.9 Python/3.14.4
Date: Sun, 20 Dec 2026 11:58:10 GMT
Content-Type: application/json
Content-Length: 38
Connection: close

$ curl.exe -I http://<EC2-IP>:8003
HTTP/1.1 200 OK
Server: Werkzeug/3.1.9 Python/3.14.4
Date: Sun, 20 Dec 2026 11:58:21 GMT
Content-Type: application/json
Content-Length: 38
Connection: close

$ curl.exe -I http://<EC2-IP>:8004
HTTP/1.1 200 OK
Server: Werkzeug/3.1.9 Python/3.14.4
Date: Sun, 20 Dec 2026 11:58:23 GMT
Content-Type: application/json
Content-Length: 38
Connection: close
```

### After (bound to 127.0.0.1, Security Group still open), tested from an external machine

```
$ ss -tln | grep -E ":800[234]"      (on the server)
LISTEN 0      2048       127.0.0.1:8003      0.0.0.0:*   
LISTEN 0      2048       127.0.0.1:8002      0.0.0.0:*   
LISTEN 0      2048       127.0.0.1:8004      0.0.0.0:*   

$ curl.exe -I --max-time 5 http://<EC2-IP>:8002   (from my laptop, Security Group still open)
curl: (7) Failed to connect to <EC2-IP> port 8002 after 3467 ms: Could not connect to server

$ curl.exe -I --max-time 5 http://<EC2-IP>:8003
curl: (7) Failed to connect to <EC2-IP> port 8003 after 3420 ms: Could not connect to server

$ curl.exe -I --max-time 5 http://<EC2-IP>:8004
curl: (7) Failed to connect to <EC2-IP> port 8004 after 3427 ms: Could not connect to server

$ curl.exe -I http://<EC2-IP>/service-a/      (through Nginx on port 80)
HTTP/1.1 200 OK
Server: nginx
Content-Type: application/json
```

## Limitations and what I would improve

- The `Server` header still says `nginx` (without version). Removing it completely needs the `headers-more` module.
- The block lists (dotfiles, extensions) are deny-lists. The better fix is to never deploy secrets or backups into the web root, or to serve only an allow-list of built assets.
- HTTP only. With more time: HTTPS (self-signed or Let's Encrypt), security headers (`X-Frame-Options`, `X-Content-Type-Options`, HSTS), rate limiting and logging of blocked requests / fail2ban.
- The services run with `nohup` for the demo. In production they would run under systemd with gunicorn.
- In the "before" state the backends answered directly and leaked `Server: Werkzeug/3.1.9 Python/3.14.4`. Binding to `127.0.0.1` hides that as well.
- The Security Group should allow only 22 (restricted to my IP), 80 and 443.
