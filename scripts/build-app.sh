#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=release
case "${1:-}" in
  --debug) mode=debug ;;
  "") ;;
  *) echo "Usage: $0 [--debug]" >&2; exit 2 ;;
esac
# Build both executables in one graph so their shared audio dependency is compiled once.
swift build -c "$mode"
bin=$(swift build -c "$mode" --show-bin-path)
mkdir -p build
work=$(mktemp -d "$PWD/build/.assemble.XXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/Foxpin.app"
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources/Skills" "$c/Helpers"
cp "$bin/FoxpinApp" "$c/MacOS/Foxpin"
cp "$bin/foxpin" "$c/Helpers/foxpin"
cp Resources/Info.plist "$c/"
scripts/compile-languages.sh "$c/Resources"
if [[ "$mode" == debug ]]; then
  plutil -replace CFBundleIdentifier -string net.nahum.foxpin.development "$c/Info.plist"
  plutil -replace CFBundleDisplayName -string "Foxpin Développement" "$c/Info.plist"
  plutil -replace CFBundleName -string "Foxpin Développement" "$c/Info.plist"
fi
cp Resources/Inspect.js NOTICE.md LICENSE "$c/Resources/"
cp -R ThirdParty Resources/Brand "$c/Resources/"
cp -R Skills/foxpin-feedback "$c/Resources/Skills/"
swift scripts/make-icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$c/Resources/AppIcon.icns"
cp Resources/Brand/icone.png build/Foxpin.png
plutil -lint "$c/Info.plist" Resources/Foxpin.entitlements
identity="${FOXPIN_SIGN_IDENTITY:--}"
if [[ -z "${FOXPIN_SIGN_IDENTITY:-}" && "$mode" == release ]]; then
  if [[ -f .foxpin-signing ]]; then
    # A local, public certificate fingerprint. Never silently change to another
    # identity when the selected certificate is missing or expired.
    identity=$(cat .foxpin-signing)
    if ! [[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || ! security find-identity -v -p codesigning | grep -Fq "$identity"; then
      echo "Identité locale indisponible. Vérifiez .foxpin-signing ou FOXPIN_SIGN_IDENTITY." >&2
      exit 1
    fi
  elif security find-identity -v -p codesigning | grep -q '"Foxpin Local Signing"'; then
    identity="Foxpin Local Signing"
  fi
fi
timestamp=--timestamp=none
if [[ "${FOXPIN_DISTRIBUTION:-0}" == 1 ]]; then
  # Never fall back to a local development identity for a public release.
  if [[ "$mode" != release || ! "${FOXPIN_SIGN_IDENTITY:-}" =~ ^[0-9A-Fa-f]{40}$ ]] ||
     ! security find-identity -v -p codesigning | grep -Fi "$identity" | grep -Fq '"Developer ID Application:'; then
    echo "Distribution requires an explicit Developer ID Application certificate fingerprint." >&2
    exit 1
  fi
  timestamp=--timestamp
fi
sign=(--force --options runtime "$timestamp" --sign "$identity")
codesign "${sign[@]}" "$c/Helpers/foxpin"
codesign "${sign[@]}" --entitlements Resources/Foxpin.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --entitlements - --xml "$app" > "$work/actual.plist" 2>/dev/null
for key in com.apple.security.device.audio-input com.apple.security.automation.apple-events; do
  test "$(/usr/libexec/PlistBuddy -c "Print :$key" "$work/actual.plist")" = true
done
test "$("$c/Helpers/foxpin" --version)" = "$(cat VERSION)"
test "$(plutil -extract CFBundleShortVersionString raw "$c/Info.plist")" = "$(cat VERSION)"
result=build/Foxpin.app
if [[ $mode == debug ]]; then result=build/development/Foxpin.app; mkdir -p build/development; fi
if [[ -e "$result" ]]; then mv "$result" "$work/previous.app"; fi
mv "$app" "$result"
echo "Foxpin · $result · $mode"
