#!/bin/bash
H=${1:-http://localhost}
for p in /.env /.git/config /db.sql /backup.zip /service-a/.env /doesnotexist /%2eenv /.well-known/test.txt; do
  echo "== curl -I $H$p"
  curl -sI "$H$p" | head -3
done
echo "== curl --path-as-is -I $H/x/../.env"
curl -sI --path-as-is "$H/x/../.env" | head -3
echo "== Server header"
curl -sI "$H/" | grep -i '^server'
echo "== Error page"
curl -s -X POST "$H/x" | tail -3
