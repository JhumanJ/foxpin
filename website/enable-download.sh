#!/bin/sh
# The website stays available even if there is no public release or GitHub is down.
# Probe only headers. No visitor data, tokens or local disk images are involved.
set -eu
cd /srv
download_ready() {
    result=$(curl --silent --head --location --proto '=https' --max-redirs 5 \
        --connect-timeout 5 --max-time 20 --output /dev/null \
        --write-out '%{http_code} %header{content-disposition}' "${FOXPIN_RELEASE_URL:?}") || return 1
    case "$result" in
        '200 attachment;'*Foxpin.dmg*) return 0 ;;
        *) return 1 ;;
    esac
}
(
    until download_ready; do
        sleep 1800
    done
    ln -sfn /srv/release current.next
    mv -Tf current.next current
    echo 'Foxpin release available. Direct downloads enabled.'
) &
