#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
built=0
foreground=0
for flag in "$@"; do
  case "$flag" in
    --built) built=1 ;;
    --foreground) foreground=1 ;;
    *) echo "Usage: $0 [--built] [--foreground]" >&2; exit 2 ;;
  esac
done
if [[ $built = 0 ]]; then scripts/build-app.sh --debug; fi
app="$PWD/build/development/Foxpin.app"
test -x "$app/Contents/MacOS/Foxpin"
sandbox=$(mktemp -d "/tmp/.install-check.XXXXXX")
mount="$sandbox/Mounted Foxpin"
mounted=0
function foxpin_close_install_test() {
  if [[ $mounted = 1 ]] && ! hdiutil detach "$mount" -quiet; then
    echo "Démontez le volume de test avant de retirer $sandbox" >&2
    return 1
  fi
  rm -rf "$sandbox"
}
trap foxpin_close_install_test EXIT
mkdir "$sandbox/Source" "$mount"
ditto "$app" "$sandbox/Source/Foxpin.app"
hdiutil create -quiet -volname "Foxpin Installation Test" -fs HFS+ -format UDZO \
  -srcfolder "$sandbox/Source" "$sandbox/Foxpin.dmg"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" -quiet "$sandbox/Foxpin.dmg"
mounted=1
touch "$sandbox/isolated-test"
export FOXPIN_HOME="$sandbox/Archives" FOXPIN_SKILL_HOME="$sandbox/Agents" FOXPIN_INSTALL_TEST_ROOT="$sandbox"
"$mount/Foxpin.app/Contents/MacOS/Foxpin" --check-interface --expect-image
function foxpin_open_installer() {
  if [[ $foreground = 1 ]]; then
    open -n -W --env "FOXPIN_INSTALL_TEST_ROOT=$sandbox" --env "FOXPIN_HOME=$FOXPIN_HOME" \
    --env "FOXPIN_SKILL_HOME=$FOXPIN_SKILL_HOME" --stdout "$sandbox/events" --stderr "$sandbox/errors" \
    "$mount/Foxpin.app" --args --test-install --check-foreground
  else
    "$mount/Foxpin.app/Contents/MacOS/Foxpin" --test-install
  fi
}
foxpin_open_installer || {
  echo "Échec de l’installation de test, code $?" >&2
  [[ ! -s "$sandbox/failure" ]] || cat "$sandbox/failure"
  exit 1
}
for ((n=0; n<300; n++)); do
  if [[ -s "$sandbox/failure" ]]; then cat "$sandbox/failure"; exit 1; fi
  if [[ -s "$sandbox/restarted" ]]; then break; fi
  sleep 0.1
done
test "$(cat "$sandbox/installed")" = "install OK"
test "$(cat "$sandbox/restarted")" = "restart OK"
installed="$sandbox/Applications/Foxpin.app"
original=$(stat -f %i "$installed")
touch "$sandbox/revisit"
foxpin_open_installer
for ((n=0; n<150; n++)); do
  if [[ -s "$sandbox/failure" ]]; then cat "$sandbox/failure"; exit 1; fi
  if [[ -s "$sandbox/revisited" ]]; then break; fi
  sleep 0.1
done
test "$(cat "$sandbox/revisited")" = "revisit OK"
test "$(stat -f %i "$installed")" = "$original"
echo "Deuxième ouverture du DMG · retour à la copie identique sans réinstallation"
if [[ $foreground = 1 ]]; then
  for stage in source installed reopen revisit; do test -s "$sandbox/focus-$stage"; done
  echo "Fenêtre au premier plan · départ, installation, relance et réouverture depuis le Dock"
fi
codesign --verify --deep --strict "$installed"
cmp "$app/Contents/MacOS/Foxpin" "$installed/Contents/MacOS/Foxpin"
test "$("$installed/Contents/Helpers/foxpin" --version)" = "$(cat VERSION)"
echo "Installation isolée depuis le DMG · copie, signature, ouverture, menu, préférences et retour aux réglages vérifiés"
