#!/bin/bash
# Test Sparkle's signed, read-only update discovery from the preceding build.
# Never run Foxpin or register the probe with Launch Services.
set -euo pipefail
if (( $# < 1 || $# > 2 )); then
  echo "Usage: $0 Foxpin.app [appcast.xml or HTTPS URL]" >&2
  exit 2
fi
root=$(cd "$(dirname "$0")/.." && pwd)
source="$1/Contents"
work=$(mktemp -d "${TMPDIR:-/tmp}/foxpin-update.XXXXXXXX")
domain="net.nahum.foxpin.probe.$(uuidgen)"
cleanup() {
  defaults delete "$domain" 2>/dev/null || true
  # cfprefsd can leave a zero-entry plist behind after deleting a domain.
  rm -f "$HOME/Library/Preferences/$domain.plist"
  rm -rf "$work"
}
trap cleanup EXIT
contents="$work/Probe.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Frameworks"
ditto "$source/Frameworks/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
plist="$contents/Info.plist"
cp "$source/Info.plist" "$plist"
chmod u+w "$plist"
build=$(plutil -extract CFBundleVersion raw "$plist")
[[ "$build" =~ ^[1-9][0-9]*$ && $build -gt 1 ]]
plutil -replace CFBundleVersion -string "$((build - 1))" "$plist"
plutil -replace CFBundleExecutable -string Probe "$plist"
plutil -insert SUDefaultsDomain -string "$domain" "$plist"
plutil -replace SUEnableAutomaticChecks -bool false "$plist"
swiftc -parse-as-library -F "$contents/Frameworks" -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$root/scripts/check-update-feed.swift" -o "$contents/MacOS/Probe"
probe=("$contents/MacOS/Probe" "$build" "$root/RELEASE_NOTES.md")
case "${2:-}" in
  ""|https://*) "${probe[@]}" "${2:-}" ;;
  *)
    # Sparkle accepts HTTP(S) only. Serve just the candidate XML over loopback.
    python3 - "${probe[@]}" "$2" <<'PYTEST'
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import subprocess
import sys
import threading

xml = Path(sys.argv[-1]).read_bytes()


class Feed(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/appcast.xml":
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/xml")
        self.send_header("Content-Length", str(len(xml)))
        self.end_headers()
        self.wfile.write(xml)


with HTTPServer(("127.0.0.1", 0), Feed) as server:
    threading.Thread(target=server.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{server.server_port}/appcast.xml"
    sys.exit(subprocess.run([*sys.argv[1:-1], url]).returncode)
PYTEST
    ;;
esac
