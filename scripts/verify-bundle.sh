#!/bin/bash
# Non-interactive checks on the actual release bundle. No installation or TCC prompt.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
app="$root/build/Foxpin.app"
version=$(cat VERSION)
work=$(mktemp -d "${TMPDIR:-/tmp}/Foxpin vérification.XXXXXX")
trap 'rm -rf "$work"' EXIT
[[ -d "$app" ]] || { echo "Exécutez scripts/build-app.sh" >&2; exit 2; }
copy="$work/Applications de test/Foxpin.app"
mkdir -p "$(dirname "$copy")"
ditto "$app" "$copy"
c="$copy/Contents"
bin="$c/Helpers/foxpin"
plist="$c/Info.plist"
codesign --verify --deep --strict --verbose=2 "$copy"
sparkle="$c/Frameworks/Sparkle.framework"
helpers="$sparkle/Versions/Current"
test -L "$helpers"
test -x "$sparkle/Sparkle"
otool -l "$c/MacOS/Foxpin" | grep -F 'path @executable_path/../Frameworks '
otool -L "$c/MacOS/Foxpin" | grep -F '@rpath/Sparkle.framework/'
if otool -L "$bin" | grep -F 'Sparkle.framework/'; then
  echo "The standalone CLI must not depend on Sparkle." >&2
  exit 1
fi
team=$(codesign -dv "$copy" 2>&1 | grep '^TeamIdentifier=')
for item in "$copy" "$bin" "$sparkle" "$helpers/Autoupdate" "$helpers/Updater.app" \
  "$helpers/XPCServices/Installer.xpc" "$helpers/XPCServices/Downloader.xpc"; do
  codesign --verify --strict "$item"
  info=$(codesign -dv --verbose=4 "$item" 2>&1)
  grep 'flags=.*runtime' <<< "$info"
  grep -Fxq "$team" <<< "$info"
done
codesign -d --entitlements - --xml "$copy" > "$work/actual.plist" 2>/dev/null
for key in com.apple.security.device.audio-input com.apple.security.automation.apple-events; do
  test "$(/usr/libexec/PlistBuddy -c "Print :$key" "$work/actual.plist")" = true
done
plutil -lint "$plist"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = net.nahum.foxpin
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
for key in NSMicrophoneUsageDescription NSAppleEventsUsageDescription; do
  test -n "$(plutil -extract "$key" raw "$plist")"
done
test "$(plutil -extract CFBundleIconFile raw "$plist")" = AppIcon
test "$(plutil -extract CFBundleName raw "$plist")" = Foxpin
if [[ "$(plutil -extract LSUIElement raw "$plist" 2>/dev/null || true)" == true ]]; then
  echo "Foxpin doit apparaître dans le Dock." >&2
  exit 1
fi
test "$(plutil -extract CFBundleExecutable raw "$plist")" = Foxpin
for asset in icone.png icone.svg menu.svg menu@2x.png symbole.svg palette.txt; do
  cmp "Resources/Brand/$asset" "$c/Resources/Brand/$asset"
done
iconutil -c iconset "$c/Resources/AppIcon.icns" -o "$work/verify.iconset"
swift scripts/check-icon.swift Resources/Brand/icone.png "$work/verify.iconset/icon_512x512@2x.png"
echo "Icône de l’app et symbole du menu · conformes aux originaux Foxpin"
test -s "$c/Resources/NOTICE.md"
cmp ThirdParty/Sparkle-LICENSE "$c/Resources/ThirdParty/Sparkle-LICENSE"
cmp Resources/Inspect.js "$c/Resources/Inspect.js"
cmp Skills/foxpin-feedback/SKILL.md "$c/Resources/Skills/foxpin-feedback/SKILL.md"
cmp Skills/foxpin-feedback/sources.py "$c/Resources/Skills/foxpin-feedback/sources.py"
for item in "$c/MacOS/Foxpin" "$bin"; do
  file "$item" | grep arm64
  if otool -l "$item" | grep -E '^ *(name|path) /.*(/\.build/|/Toolchains/|/PackageFrameworks )|^ *(name|path) /Users/'; then
    echo "Référence de compilation locale dans le binaire" >&2
    exit 1
  fi
done
if [[ ! -f build/Exemple/sessions/70c45c31-3ecd-49e1-9af0-b44e139783f8/prompt.md ||
      ! -f build/Exemple/sessions/22222222-2222-4222-8222-222222222222/prompt.md ||
      ! -f build/Exemple/sessions/18000000-1900-4000-8000-000000000003/prompt.md ]]; then
  FOXPIN_LANGUAGE=fr FOXPIN_FIXTURE_ROOT="$root/build/Exemple" swift test --filter 'writeExample|frameworkArchive|writeFundsExample'
fi
cd "$work"
test "$("$bin" --version)" = "$version"
python3 "$root/scripts/cli_test.py" "$bin" "$root/build/Exemple"
python3 "$root/scripts/check-languages.py" "$c/Resources"
python3 "$root/scripts/test-languages.py" "$bin" "$root/build/Exemple"
FOXPIN_HOME="$work/Archives" FOXPIN_SKILL_HOME="$work/Agents" "$c/MacOS/Foxpin" --check-interface
# Launch Services associates privacy preflight with the app, not the invoking terminal.
open -n -g -W --env FOXPIN_LANGUAGE=fr --env "FOXPIN_HOME=$work/Archives" --stdout "$work/status" --stderr "$work/errors" "$app" --args --check-permissions
cat "$work/status"
grep -q 'Extracteur · inclus' "$work/status"
grep -q 'Skill · inclus' "$work/status"
echo "Bundle valide · Foxpin $version"
