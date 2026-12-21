#!/bin/bash
# Author's Mac only. The default action notarizes a local release candidate.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "Foxpin release: $*" >&2; exit 1; }
usage="Usage: scripts/release.sh [--publish] (default: prepare a local, notarized DMG)"
publish=0
case "$#:${1:-}" in
  0:) ;;
  1:--publish) publish=1 ;;
  1:--help|1:-h) echo "$usage"; exit 0 ;;
  *) fail "$usage" ;;
esac

export GH_HOST=github.com GH_PROMPT_DISABLED=1
repo=JhumanJ/foxpin
api="repos/$repo"
commit=$(git rev-parse HEAD)
version=$(git show "$commit:VERSION")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Invalid VERSION."
tag="v$version"
output="$PWD/build/releases/$tag"
# Only public references are stored in the checkout's private Git config.
# Never reuse the development identity from .foxpin-signing for distribution.
identity=${FOXPIN_SIGN_IDENTITY:-$(git config --local --get foxpin.signIdentity || true)}
profile=${FOXPIN_NOTARY_PROFILE:-$(git config --local --get foxpin.notaryProfile || true)}
[[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] || fail "Set foxpin.signIdentity or FOXPIN_SIGN_IDENTITY to a Developer ID Application fingerprint."
[[ -n "$profile" ]] || fail "Set foxpin.notaryProfile or FOXPIN_NOTARY_PROFILE to an existing Keychain profile."
security find-identity -v -p codesigning | awk -v id="$identity" '
  toupper($2) == toupper(id) && /"Developer ID Application:/ { found=1 }
  END { exit !found }' || fail "Valid Developer ID Application identity unavailable."

previous=$(gh api "$api/releases/latest" --jq .tag_name)
[[ "$previous" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Could not identify previous release."
check_target() {
  [[ $(gh api "$api/releases/latest" --jq .tag_name) == "$previous" ]] || fail "Latest release changed."
  local main refs target checks
  main=$(gh api "$api/commits/main" --jq .sha)
  [[ "$main" == "$commit" ]] || fail "HEAD differs from $repo main."
  checks=$(gh api "$api/actions/workflows/checks.yml/runs?branch=main&event=push&head_sha=$commit&per_page=1" \
    --jq '.workflow_runs[0] | select(.status == "completed") | .conclusion')
  [[ "$checks" == success ]] || fail "GitHub Checks must pass on main for $commit before release."
  refs=$(gh api "$api/git/matching-refs/tags/$tag" --jq '.[].ref')
  if grep -Fxq "refs/tags/$tag" <<<"$refs"; then
    [[ ${1:-} == draft ]] || fail "Remote tag $tag already exists."
    target=$(gh api "$api/git/ref/tags/$tag" --jq .object.sha)
    [[ "$target" == "$commit" ]] || fail "The draft tag points at another commit."
  fi
}
check_target
releases=$(gh api --paginate "$api/releases?per_page=100" --jq '.[].tag_name')
! grep -Fxq "$tag" <<<"$releases" || fail "Release or draft $tag already exists."

mkdir -p build/releases
work=$(mktemp -d "$PWD/build/releases/.release.XXXXXXXX")
mounted=0
mount="$work/Image"
cleanup() {
  if [[ $mounted == 1 ]] && ! hdiutil detach -quiet "$mount"; then
    echo "Unmount $mount before removing $work" >&2
    return 1
  fi
  rm -rf "$work"
}
trap cleanup EXIT
mkdir "$work/files" "$work/source"
git archive "$commit" | tar -xf - -C "$work/source"
# Read the published tag directly, including in a shallow checkout without tags.
gh api "$api/contents/Resources/Info.plist?ref=$previous" -H 'Accept: application/vnd.github.raw+json' > "$work/previous.plist"
[[ $(plutil -extract CFBundleShortVersionString raw "$work/previous.plist") == "${previous#v}" ]] ||
  fail "Previous release does not match its tag."
appcast=(python3 "$work/source/scripts/appcast.py" --previous "$work/previous.plist")
assets=(Foxpin.dmg Foxpin.dmg.sha256 appcast.xml)
dmg="$work/files/Foxpin.dmg"
identifier="net.nahum.foxpin.dmg.$commit"

check_signature() {
  local info
  codesign --verify --strict "$1"
  info=$(codesign -dv --verbose=4 "$1" 2>&1)
  grep -q '^Authority=Developer ID Application:' <<<"$info" || fail "Unexpected signer for $1."
  grep -q '^Timestamp=.' <<<"$info" || fail "Missing secure timestamp for $1."
  if [[ "$1" == "$dmg" ]]; then
    grep -Fxq "Identifier=$identifier" <<<"$info" || fail "DMG belongs to another commit."
    codesign -d --extract-certificates="$work/cert" "$dmg"
    shasum -a 1 "$work/cert0" | awk -v id="$identity" 'toupper($1) == toupper(id) { found=1 } END { exit !found }' || fail "Wrong DMG signer."
  else
    grep -q 'flags=.*runtime' <<<"$info" || fail "Hardened runtime missing for $1."
  fi
}

if [[ -e "$output" ]]; then
  [[ $publish == 1 ]] || fail "$output already exists. Inspect it before publishing."
  for asset in "${assets[@]}"; do cp "$output/$asset" "$work/files/"; done
  # Restore only the pinned tools. A candidate is never rebuilt or re-signed.
  (cd "$work/source" && swift package --force-resolved-versions resolve)
  appcast+=(--verify)
else
  (
    cd "$work/source"
    FOXPIN_SIGN_IDENTITY="$identity" FOXPIN_DISTRIBUTION=1 scripts/build-app.sh
    check_signature build/Foxpin.app/Contents/Helpers/foxpin
    check_signature build/Foxpin.app
    scripts/package.sh
    mv build/Foxpin.dmg "$dmg"
  )
  codesign --timestamp --sign "$identity" --identifier "$identifier" "$dmg"
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format json > "$work/result.json"
  status=$(plutil -extract status raw "$work/result.json")
  [[ "$status" == Accepted ]] || fail "Apple returned $status. Check notarytool history and log."
  xcrun stapler staple "$dmg"
  (cd "$work/files" && shasum -a 256 Foxpin.dmg > Foxpin.dmg.sha256)
fi

(cd "$work/files" && shasum -a 256 Foxpin.dmg | cmp - Foxpin.dmg.sha256)
check_signature "$dmg"
hdiutil verify -quiet "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature -vv "$dmg"
mkdir "$mount"
hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mount" -quiet "$dmg"
mounted=1
codesign --verify --deep --strict "$mount/Foxpin.app"
spctl --assess --type execute -vv "$mount/Foxpin.app"
"${appcast[@]}" "$mount/Foxpin.app/Contents/Info.plist" "$work/files"
# Fetch the signed candidate with the exact Sparkle framework we are shipping.
"$work/source/scripts/check-update-feed.sh" "$mount/Foxpin.app" "$work/files/appcast.xml"
hdiutil detach -quiet "$mount"
mounted=0
cd "$work/files"
if [[ ! -e "$output" ]]; then
  mkdir "$output"
  cp "${assets[@]}" "$output/"
fi
echo "Verified $output/Foxpin.dmg for $commit"
[[ $publish == 1 ]] || exit 0

check_target
gh release create "$tag" "${assets[@]}" --repo "$repo" --target "$commit" --draft \
  --title "Foxpin $version" --notes-file "$work/source/RELEASE_NOTES.md"
# The draft stays private if any upload is missing, incomplete or different.
expected=$(shasum -a 256 "${assets[@]}" | awk '{ print $2 " sha256:" $1 }')
actual=$(gh api --paginate "$api/releases?per_page=100" --jq \
  ".[] | select(.tag_name == \"$tag\" and .draft and (.prerelease | not) and .target_commitish == \"$commit\") |
  .assets | select(length == ${#assets[@]}) | sort_by(.name)[] | select(.state == \"uploaded\") | .name + \" \" + .digest")
[[ "$expected" == "$actual" ]] || fail "Check the GitHub draft. Uploaded assets differ."
check_target draft
gh release edit "$tag" --repo "$repo" --draft=false --latest
target=$(gh api "$api/git/ref/tags/$tag" --jq .object.sha)
url=$(gh api "$api/releases/latest" --jq \
  "select(.tag_name == \"$tag\" and (.draft | not) and (.prerelease | not)) | .html_url")
[[ "$target" == "$commit" && "$url" == "https://github.com/$repo/releases/tag/$tag" ]] ||
  fail "GitHub did not confirm the expected latest release. Check the release before retrying."
echo "Published and verified $url"
