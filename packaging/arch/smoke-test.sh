#!/bin/bash
# Checks that an installed odio-kiosk renders a page: it has to fetch a local
# one and run its script, which requests /js-42. `--version` would not do, as
# the kiosk has no such option and the engine only starts with a page.
#
# Run as root in a throwaway container, with python installed. It covers
# neither linuxfb (no /dev/fb0 there, so offscreen) nor Chromium's sandbox
# (no user namespaces).
set -euo pipefail

work=$(mktemp -d)
chmod 755 "$work"
mkdir "$work/www"
echo '<script>fetch("/js-" + 6 * 7)</script>' > "$work/www/index.html"

python3 -m http.server 8099 --bind 127.0.0.1 -d "$work/www" > "$work/http.log" 2>&1 &
server=$!
kiosk=
trap 'kill $server $kiosk 2>/dev/null || true' EXIT

for _ in {1..20}; do
  curl -fso /dev/null http://127.0.0.1:8099/ && break
  sleep 0.5
done

id kiosk-test >/dev/null 2>&1 || useradd -m kiosk-test
setpriv --reuid=kiosk-test --regid=kiosk-test --init-groups \
  env HOME=/home/kiosk-test XDG_RUNTIME_DIR=/tmp QTWEBENGINE_DISABLE_SANDBOX=1 \
    QTWEBENGINE_CHROMIUM_FLAGS='--disable-gpu --disable-gpu-compositing' \
  odio-kiosk -platform offscreen http://127.0.0.1:8099/ > "$work/kiosk.log" 2>&1 &
kiosk=$!

for _ in {1..60}; do
  if grep -q 'GET /js-42 ' "$work/http.log"; then
    test -f /home/kiosk-test/.pki/nssdb/cert9.db
    echo "smoke-test: page loaded, script run, NSS database written"
    exit 0
  fi
  kill -0 "$kiosk" 2>/dev/null || break
  sleep 0.5
done

echo "smoke-test: the page's script never ran" >&2
echo "--- kiosk" >&2; cat "$work/kiosk.log" >&2
echo "--- http" >&2; cat "$work/http.log" >&2
exit 1
