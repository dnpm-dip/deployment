#!/bin/bash
# Checks that a second run of init.sh keeps what a site adapted.
set -euo pipefail

repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
workDirectory=$(mktemp -d)
trap 'rm -rf "$workDirectory"' EXIT

cp -R "$repository/." "$workDirectory"
rm -rf "$workDirectory/.git" "$workDirectory/.env"
cd "$workDirectory"

adaptedFiles=(
  certs/dnpm-server-cert.pem
  nginx/sites-enabled/tls-reverse-proxy.conf
  backend-config/config.xml
  authup/provisioning/site.yaml
  nginx/sites-enabled-authup/tls-reverse-proxy.conf
)
removedFile=certs/dnpm-client-key.pem

for file in "${adaptedFiles[@]}" "$removedFile"; do rm -f "$file"; done

./init.sh

for file in "${adaptedFiles[@]}" "$removedFile"; do
  if [ ! -f "$file" ]; then
    echo "FAIL: the first run did not create $file"
    exit 1
  fi
done

for file in "${adaptedFiles[@]}"; do echo changed > "$file"; done
rm "$removedFile"

./init.sh

failed=0
for file in "${adaptedFiles[@]}"; do
  if [ "$(cat "$file")" = changed ]; then
    echo "ok:   $file was kept"
  else
    echo "FAIL: $file was overwritten"
    failed=1
  fi
done

if [ -f "$removedFile" ]; then
  echo "ok:   $removedFile was created again"
else
  echo "FAIL: $removedFile was not created again"
  failed=1
fi

exit "$failed"
