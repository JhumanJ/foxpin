#!/bin/bash
# Keep the signed app intact, verify it in the read-only disk image and
# publish the file locally. Nothing is installed, uploaded or notarized.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Foxpin.app"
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
mkdir "$work/Foxpin" "$mount"
ditto "$app" "$work/Foxpin/Foxpin.app"
cp "$app/Contents/Resources/AppIcon.icns" "$work/Foxpin/.VolumeIcon.icns"
if xcrun --find SetFile >/dev/null 2>&1; then xcrun SetFile -a C "$work/Foxpin"; fi
image="$work/Foxpin.dmg"
hdiutil create -quiet -volname Foxpin -fs HFS+ -format UDZO -srcfolder "$work/Foxpin" "$image"
hdiutil verify -quiet "$image"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" -quiet "$image"
mounted=1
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
mv -f "$image" build/Foxpin.dmg
echo "Image disque vérifiée · build/Foxpin.dmg · $version"
