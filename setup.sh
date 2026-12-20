#!/bin/bash
# Sets up the whole demo on a fresh Ubuntu 22.04/24.04 machine (needs sudo).
set -euo pipefail
REPO="$(cd "$(dirname "$0")" && pwd)"

echo "[1/6] Installing packages"
sudo apt-get update -y
sudo apt-get install -y nginx python3 python3-venv curl

echo "[2/6] Python venv + Flask"
python3 -m venv "$REPO/.venv"
"$REPO/.venv/bin/pip" install -q flask

echo "[3/6] Deploying frontend (with the fake secret/backup files used for testing)"
WEB=/var/www/app-frontend/build
sudo rm -rf "$WEB"
sudo mkdir -p /var/www/app-frontend
sudo cp -a "$REPO/frontend/build" "$WEB"
# the fake .git folder is stored as 'dot-git' in the repo so Git does not treat it as a nested repo
[ -d "$WEB/dot-git" ] && sudo mv "$WEB/dot-git" "$WEB/.git"
sudo mkdir -p "$WEB/.well-known"
echo ok | sudo tee "$WEB/.well-known/test.txt" >/dev/null
sudo chmod -R a+rX /var/www/app-frontend

echo "[4/6] Starting services on 127.0.0.1:8002-8004"
pkill -f "services/service-./app.py" || true
for s in a b c; do
  nohup "$REPO/.venv/bin/python" "$REPO/services/service-$s/app.py" >"/tmp/service-$s.log" 2>&1 &
done
sleep 2

echo "[5/6] Installing hardened Nginx config"
sudo rm -f /etc/nginx/sites-enabled/default
sudo cp "$REPO/nginx/portal.hardened.conf" /etc/nginx/sites-available/portal
sudo ln -sf /etc/nginx/sites-available/portal /etc/nginx/sites-enabled/portal
# Ubuntu's nginx.conf ships 'server_tokens build;' -> force it off globally too
sudo sed -i 's/^\(\s*\)server_tokens [a-z]*;/\1server_tokens off;/' /etc/nginx/nginx.conf
sudo nginx -t
sudo systemctl enable nginx >/dev/null 2>&1 || true
sudo systemctl restart nginx

echo "[6/6] Running security checks"
bash "$REPO/tests/run_tests.sh" http://localhost
