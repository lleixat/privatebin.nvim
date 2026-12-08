#!/usr/bin/env bash
# Start a throwaway PrivateBin container, run the end-to-end suite against it,
# then remove the container.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
image=${E2E_IMAGE:-privatebin/nginx-fpm-alpine}
port=${E2E_PORT:-18080}
down_port=${E2E_DOWN_PORT:-18099}
name=privatebin-nvim-e2e-$$
work=$(mktemp -d)

cleanup() {
    docker rm -f "$name" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT

cat >"$work/config.json" <<JSON
{
  "bin": [
    { "host": "http://127.0.0.1:$port", "name": "Local PrivateBin" },
    { "host": "http://localhost:$port", "name": "Local Alias" },
    { "host": "http://127.0.0.1:$down_port", "name": "Down" }
  ],
  "expire": "1day",
  "formatter": "plaintext",
  "burn-after-reading": true,
  "gzip": true
}
JSON

docker run -d --name "$name" -p "127.0.0.1:$port:8080" \
    -v "$root/tests/e2e/conf.php:/srv/cfg/conf.php:ro" "$image" >/dev/null

for _ in $(seq 1 60); do
    [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 200 ] && break
    sleep 1
done

cd "$root"
E2E_CONFIG="$work/config.json" E2E_PORT="$port" nvim --headless --clean -u NONE \
    --cmd "set rtp^=." --cmd "runtime plugin/privatebin.lua" -c "luafile tests/e2e/run.lua"
