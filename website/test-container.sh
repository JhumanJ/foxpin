#!/bin/sh
# Usage: docker build -t foxpin-web website && website/test-container.sh foxpin-web
set -eu
docker run --network none --rm -i --entrypoint sh "${1:?expected a local image tag}" -eu <<'CONTAINER'
test -z "$(find /srv -iname '*.dmg' -print)"
test "$(readlink /srv/current)" = /srv/source
test "$FOXPIN_RELEASE_URL" = https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg
# Simulate a missing release, an HTML page, then an actual attachment.
mkdir /tmp/bin
cat >/tmp/bin/curl <<'EOF'
#!/bin/sh
test "$1" = --silent && test "$2" = --head || exit 1
cat /tmp/response
EOF
cat >/tmp/bin/sleep <<'EOF'
#!/bin/sh
test "$1" = 1800 || exit 1
touch /tmp/retrying
while test -e /tmp/retrying; do /bin/sleep 0.05; done
EOF
chmod +x /tmp/bin/*
echo "404 " >/tmp/response
PATH="/tmp/bin:$PATH" /docker-entrypoint.d/40-enable-download.sh
nginx
wait_for() {
    for attempt in $(seq 1 80); do
        if "$@"; then return; fi
        sleep 0.05
    done
    echo "Timed out: $*" >&2
    exit 1
}
wait_for test -f /tmp/retrying
curl -fsS http://127.0.0.1/ >/tmp/page
grep -Fq 'class="github-link" href="https://github.com/JhumanJ/foxpin"' /tmp/page
test "$(grep -Fc 'class="button primary download" disabled' /tmp/page)" = 3
if grep -Eq '#build-from-source|id="install"|\.zip' /tmp/page; then exit 1; fi
echo "200 text/html" >/tmp/response
rm /tmp/retrying
wait_for test -f /tmp/retrying
test "$(readlink /srv/current)" = /srv/source
echo '200 attachment; filename="Foxpin.dmg"' >/tmp/response
rm /tmp/retrying
wait_for test /srv/current -ef /srv/release
for lang in '' fr/ es/ de/ it/ pt/ zh/ ja/ ko/ ru/; do
    curl -fsS "http://127.0.0.1/$lang" >/tmp/page
    grep -Fq "rel=\"canonical\" href=\"https://getfoxpin.com/$lang\"" /tmp/page
    test "$(grep -Fc "$FOXPIN_RELEASE_URL" /tmp/page)" = 3
done
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/Foxpin.dmg)" = 404
test "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/unknown)" = 404
curl -sSI http://127.0.0.1/fr | grep -qi '^Location: /fr/'
echo 'Verified release switch, ten locales, canonical URLs, redirects and 404s.'
CONTAINER
