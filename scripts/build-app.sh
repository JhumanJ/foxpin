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
mkdir -p "$c/MacOS" "$c/Resources/Skills" "$c/Helpers" "$c/Frameworks"
cp "$bin/FoxpinApp" "$c/MacOS/Foxpin"
cp "$bin/foxpin" "$c/Helpers/foxpin"
# Preserve Sparkle's versioned framework layout and executable helpers.
sparkle="$c/Frameworks/Sparkle.framework"
ditto "$bin/Sparkle.framework" "$sparkle"
# SwiftPM also emits absolute search paths to its build folder and Xcode.
# Never load an update framework from those paths outside the built app.
for executable in "$c/MacOS/Foxpin" "$c/Helpers/foxpin"; do
  paths=$(otool -l "$executable" | sed -En 's@^ *path (/.*/(PackageFrameworks|Toolchains/.*)) \(offset [0-9]+\)$@\1@p')
  [[ -n "$paths" ]] || continue
  if codesign -dv "$executable" 2>/dev/null; then codesign --remove-signature "$executable"; fi
  while IFS= read -r path; do
    install_name_tool -delete_rpath "$path" "$executable"
  done <<< "$paths"
done
otool -l "$c/MacOS/Foxpin" | grep -F 'path @executable_path/../Frameworks ' > /dev/null
otool -L "$c/MacOS/Foxpin" | grep -F '@rpath/Sparkle.framework/' > /dev/null
cp Resources/Info.plist "$c/"
scripts/compile-languages.sh "$c/Resources"
if [[ "$mode" == debug ]]; then
  plutil -replace CFBundleIdentifier -string net.nahum.foxpin.development "$c/Info.plist"
  plutil -replace CFBundleDisplayName -string "Foxpin Développement" "$c/Info.plist"
  plutil -replace CFBundleName -string "Foxpin Développement" "$c/Info.plist"
fi
cp Resources/Inspect.js NOTICE.md LICENSE "$c/Resources/"
cp -R ThirdParty Resources/Brand "$c/Resources/"
mkdir -p "$c/Resources/Skills/foxpin-feedback"
cp Skills/foxpin-feedback/{SKILL.md,sources.py} "$c/Resources/Skills/foxpin-feedback/"
swift scripts/make-icon.swift "$work/AppIcon.iconset"
iconutil -c icns "$work/AppIcon.iconset" -o "$c/Resources/AppIcon.icns"
cp Resources/Brand/icone.png build/Foxpin.png
plutil -lint "$c/Info.plist" Resources/Foxpin.entitlements
identity="${FOXPIN_SIGN_IDENTITY:--}"
# Keep the configured local identity across development rebuilds too. An
# ad-hoc signature changes with the binary and can invalidate macOS grants.
if [[ -z "${FOXPIN_SIGN_IDENTITY:-}" ]]; then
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
  plutil -insert FoxpinDistribution -bool true "$c/Info.plist"
  timestamp=--timestamp
fi
sign=(--force --options runtime "$timestamp" --sign "$identity")
# Sign from the inside out. The downloader has its own sandbox configuration.
helpers="$sparkle/Versions/Current"
codesign "${sign[@]}" "$helpers/XPCServices/Installer.xpc"
codesign "${sign[@]}" --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
codesign "${sign[@]}" "$helpers/Autoupdate"
codesign "${sign[@]}" "$helpers/Updater.app"
codesign "${sign[@]}" "$sparkle"
codesign "${sign[@]}" "$c/Helpers/foxpin"
entitlements=Resources/Foxpin.entitlements
# Ad hoc and self-signed builds lack the team ID required for dyld to load
# an embedded framework. Never grant this exception to a distribution build.
# Consume all of codesign's output. With pipefail, grep -q can cause a SIGPIPE
# and silently skip the local exception even after matching the team ID.
if [[ "${FOXPIN_DISTRIBUTION:-0}" != 1 ]] && codesign -dv "$sparkle" 2>&1 | grep -Fx 'TeamIdentifier=not set' >/dev/null; then
  entitlements="$work/local.entitlements"
  cp Resources/Foxpin.entitlements "$entitlements"
  /usr/libexec/PlistBuddy -c 'Add :com.apple.security.cs.disable-library-validation bool true' "$entitlements"
fi
codesign "${sign[@]}" --entitlements "$entitlements" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -d --entitlements - --xml "$app" > "$work/actual.plist" 2>/dev/null
for key in com.apple.security.device.audio-input com.apple.security.automation.apple-events; do
  test "$(/usr/libexec/PlistBuddy -c "Print :$key" "$work/actual.plist")" = true
done
if [[ "${FOXPIN_DISTRIBUTION:-0}" == 1 ]]; then
  if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.cs.disable-library-validation' "$work/actual.plist" &>/dev/null; then
    echo "Distribution builds must enforce library validation." >&2
    exit 1
  fi
fi
test "$("$c/Helpers/foxpin" --version)" = "$(cat VERSION)"
test "$(plutil -extract CFBundleShortVersionString raw "$c/Info.plist")" = "$(cat VERSION)"
result=build/Foxpin.app
if [[ $mode == debug ]]; then result=build/development/Foxpin.app; mkdir -p build/development; fi
if [[ -e "$result" ]]; then mv "$result" "$work/previous.app"; fi
mv "$app" "$result"
echo "Foxpin · $result · $mode"
