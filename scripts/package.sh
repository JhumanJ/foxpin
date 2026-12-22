#!/bin/bash
# Keep the signed app intact, verify it in the read-only disk image and
# publish the file locally. Nothing is installed, uploaded or notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
output=build
case "$#:${1:-}" in
  0:) ;;
  1:--debug) output=build/development ;;
  *) echo "Usage: $0 [--debug]" >&2; exit 2 ;;
esac
app="$PWD/$output/Foxpin.app"
[[ -x "$app/Contents/MacOS/Foxpin" ]] || { echo "Exécutez scripts/build-app.sh" >&2; exit 2; }
codesign --verify --deep --strict "$app"
version=$(cat VERSION)
work=$(mktemp -d "$PWD/build/.package.XXXXXX")
mount="$work/Image"
mounted=0
function foxpin_close_image() {
  if [[ $mounted = 1 ]] && ! hdiutil detach "$mount" -quiet; then
    echo "Démontez le volume de test avant de retirer $work" >&2
    return 1
  fi
  rm -rf "$work"
}
trap foxpin_close_image EXIT
# Render both resolutions from the same artwork. Only the packaging Mac
# needs the pinned metadata writers. Nothing is installed into the app.
python3 -m pip --isolated --disable-pip-version-check install --quiet --no-compile \
  --only-binary=:all: --no-deps --require-hashes --target "$work/tools" -r scripts/dmg-requirements.txt
function foxpin_layout() {
  PYTHONPATH="$work/tools" python3 -sB scripts/dmg-layout.py "$1" "$mount"
}
swift scripts/dmg-background.swift "$work"
tiffutil -cathidpicheck "$work/background-1.png" "$work/background-2.png" -out "$work/background.tiff"
mkdir "$mount"
# Keep the volume and file IDs intact when converting the writable image.
size=$(( $(du -sk "$app" | cut -f1) + 32768 ))
hdiutil create -quiet -volname Foxpin -fs HFS+ -size "${size}k" -nospotlight "$work/layout.dmg"
hdiutil attach -nobrowse -noautoopen -mountpoint "$mount" -quiet "$work/layout.dmg"
mounted=1
ditto "$app" "$mount/Foxpin.app"
ln -s /Applications "$mount/Applications"
cp "$app/Contents/Resources/AppIcon.icns" "$mount/.VolumeIcon.icns"
cp "$work/background.tiff" "$mount/.background.tiff"
xcrun SetFile -a C "$mount"
foxpin_layout create
hdiutil detach -quiet "$mount"
mounted=0
image="$work/Foxpin.dmg"
hdiutil convert -quiet "$work/layout.dmg" -format UDZO -o "$image"
hdiutil verify -quiet "$image"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" -quiet "$image"
mounted=1
foxpin_layout verify
swift scripts/dmg-background.swift "$work" "$mount"
cmp "$work/background.tiff" "$mount/.background.tiff"
copy="$mount/Foxpin.app"
codesign --verify --deep --strict "$copy"
cmp "$copy/Contents/Resources/AppIcon.icns" "$mount/.VolumeIcon.icns"
cmp "$app/Contents/Resources/AppIcon.icns" "$copy/Contents/Resources/AppIcon.icns"
iconutil -c iconset "$mount/.VolumeIcon.icns" -o "$work/volume.iconset"
swift scripts/check-icon.swift Resources/Brand/icone.png "$work/volume.iconset/icon_512x512@2x.png"
cmp "$copy/Contents/MacOS/Foxpin" "$app/Contents/MacOS/Foxpin"
test "$("$copy/Contents/Helpers/foxpin" --version)" = "$version"
FOXPIN_HOME="$work/Archives" FOXPIN_SKILL_HOME="$work/Agents" "$copy/Contents/MacOS/Foxpin" --check-interface --expect-image
hdiutil detach -quiet "$mount"
mounted=0
mv -f "$image" "$output/Foxpin.dmg"
echo "Image disque vérifiée · $output/Foxpin.dmg · $version"
