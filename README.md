# Nginx Hardening Assignment

Three small Flask apps (ports 8002, 8003, 8004) sit behind Nginx on an Ubuntu EC2 instance. Nginx serves a static frontend and proxies `/service-a/`, `/service-b/` and `/service-c/` to the apps. The task was to harden this setup so that sensitive files, the Nginx version and the backend ports are not exposed.

## What is in this repo

- `services/` has the three Flask apps. They listen on `127.0.0.1` by default. I added a `BIND_HOST` variable only so I could bring back the "before" state (`0.0.0.0`) for testing.
- `frontend/build/` has a simple `index.html` plus fake secret and backup files for testing: `.env`, `db.sql`, `backup.zip`, `config.bak`, `settings.old`, `index.html~` and `.config.swp`. The fake `.git` folder is called `dot-git` here, because Git does not like a second `.git` folder inside a repo. `setup.sh` renames it back.
- `nginx/portal.original.conf` is the config we were given.
- `nginx/portal.hardened.conf` is my final config, with the changes marked in comments.
- `tests/` has `run_tests.sh` and the before/after outputs.
- `setup.sh` sets everything up on an Ubuntu machine.

## How to run it

```bash
git clone https://github.com/Santoshmehta799/nginx-hardening-assignment.git
cd nginx-hardening-assignment
bash setup.sh
```

The script needs sudo. It installs Nginx and Python, makes a venv with Flask, copies the frontend and the fake files to `/var/www/app-frontend/build`, starts the three apps on `127.0.0.1`, installs the hardened Nginx config and runs the checks at the end. Please use a fresh Ubuntu machine, because it removes the default Nginx site and replaces `/var/www/app-frontend`.

To run the checks again: `bash tests/run_tests.sh http://localhost`

## What was wrong with the given config

1. Nothing blocks dotfiles or backup files. `/.env`, `/.git/config`, `/db.sql` and `/backup.zip` all returned `200` with the real file content.
2. Encoded paths worked too. `/%2eenv` and `/x/../.env` also gave me the real `.env`.
3. `try_files $uri $uri/ /index.html` sends every unknown path to the frontend with a `200`. That is fine for a single page app, but it means a missing or blocked file never gives a clean `404` unless I add explicit rules.
4. The Nginx version was visible in the `Server` header and on error pages (`nginx/1.28.3 (Ubuntu)`). Ubuntu's default `nginx.conf` also has `server_tokens build;`, so I had to change that too.
5. `/service-a/.env` returned `404`, but only because Flask has no such route. Nginx did nothing there.
6. Nothing protects ports 8002-8004. If an app listens on `0.0.0.0` and the Security Group is open, anyone can skip Nginx. I tested this (see below).
7. A simple "block everything that starts with a dot" rule would also break `/.well-known/`, which is needed for HTTPS certificates. So that path needs an exception.

## What I changed

1. **`server_tokens off;`** in the server block and in `nginx.conf`. The version is gone from the header and from error pages.
2. **Block dotfiles:** `location ~ /\.(?!well-known/) { return 404; }`. This catches `.env`, `.git`, `.htaccess` and so on, but lets `.well-known` through. Nginx matches regex locations after it decodes and cleans the path, so `/%2eenv` and `/x/../.env` are caught as well. It also works under `/service-a/` and the others, so the request never reaches the backend.
3. **Block backup files:** `location ~* (\.(bak|sql|zip|old|swp|orig|save|dump|tar|gz)|~)$ { return 404; }`. This covers backups, dumps and editor leftovers.
4. **`.well-known` rule:** `location /.well-known/ { try_files $uri =404; }`. It stays reachable, and a missing file there gives a real `404` instead of the frontend page.
5. **Backend ports:** the apps listen on `127.0.0.1` only, so only Nginx can reach them. I did it in the app instead of only in a firewall, so even if the Security Group is opened by mistake, nothing is listening on the public interface. I did not use Docker, so there is no Docker-and-ufw problem either.

I return `404` and not `403`, so the response does not even confirm that the file exists. The frontend fallback is still there for normal pages, and it does no harm now because the blocked paths are handled earlier.

## Test results

The tests are in `tests/run_tests.sh`. After hardening I expect `404` for every sensitive path, `200` for `/.well-known/test.txt`, and no version number anywhere. `/doesnotexist` still returns `200` on purpose, because of the frontend fallback. It is not a blocked file.

One note on the "before" output: `/.well-known/test.txt` shows `200` there, but I had not created that file yet at that time, so it was only the frontend fallback. In the "after" output it is the real file, and a missing file in that folder gives `404`.

### Before (given config)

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

### After (hardened config)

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

## Backend ports (8002-8004)

On my EC2 the three apps normally run as systemd services (gunicorn, bound to `127.0.0.1`). To show the "before" state I stopped them, started the apps with `BIND_HOST=0.0.0.0` and opened 8002-8004 in the Security Group. I tested from my own laptop, not from the server. For the "after" state I started the normal services again and kept the Security Group open on purpose, so the test shows that the binding is what protects the ports, not the firewall. I replaced my server IP with `<EC2-IP>` below. After the test I closed those ports again.

### Before (apps on 0.0.0.0, Security Group open)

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

### After (apps on 127.0.0.1, Security Group still open)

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

In the "before" state the apps also showed `Server: Werkzeug/3.1.9 Python/3.14.4` to anyone. That is gone now too, because only Nginx is reachable.

## Limitations and what I would do with more time

- The `Server` header still says `nginx`, just without the version. Removing it fully needs the `headers-more` module.
- Blocking by name or extension is only a safety net. The real fix is to never put secrets or backups in the web root, or to serve only the built files.
- It is HTTP only. I would add HTTPS (self-signed or Let's Encrypt), security headers (`X-Frame-Options`, `X-Content-Type-Options`, HSTS), rate limiting, and logging of blocked requests or fail2ban.
- On my EC2 the apps run under systemd with gunicorn. `setup.sh` starts them as plain background processes to keep the setup short.
- The Security Group should only allow port 22 (from my IP only), and 80/443.
