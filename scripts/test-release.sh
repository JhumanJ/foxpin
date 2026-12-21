#!/bin/bash
# Exercise the release decisions offline. Only git and local file tools are real.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/foxpin-release-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/scripts" "$work/stubs" "$work/Resources"
cp scripts/release.sh scripts/appcast.py "$work/scripts/"
cp Resources/Info.plist "$work/Resources/"
export TEST_ROOT="$work"
cd "$work"
echo 1.2.3 > VERSION
echo 'Support for <updates> & résumé.' > RELEASE_NOTES.md
plutil -replace CFBundleShortVersionString -string 1.2.3 Resources/Info.plist
plutil -replace CFBundleVersion -string 10 Resources/Info.plist
plutil -replace SUPublicEDKey -string fixture Resources/Info.plist
cp Resources/Info.plist previous.plist
plutil -replace CFBundleShortVersionString -string 1.2.2 previous.plist
plutil -replace CFBundleVersion -string 9 previous.plist
cat > scripts/build-app.sh <<'EOF'
#!/bin/bash
set -eu
test "$FOXPIN_DISTRIBUTION" = 1
test "$FOXPIN_SIGN_IDENTITY" = "$FIXTURE_CERT"
swift package --force-resolved-versions resolve
mkdir build
EOF
cat > scripts/package.sh <<'EOF'
#!/bin/bash
echo fixture > build/Foxpin.dmg
EOF
cat > scripts/check-update-feed.sh <<'EOF'
#!/bin/bash
set -eu
test -e "$LOG.mounted"
test -f "$1/Contents/Info.plist"
test -s "$2"
test -z "${REJECT_PROBE:-}"
EOF
chmod +x scripts/*.sh
git init -q
git add scripts VERSION Resources RELEASE_NOTES.md
git -c user.email=test@example.com -c user.name=Fixture -c commit.gpgsign=false commit -qm fixture
export SHA=$(git rev-parse HEAD)
export FIXTURE_CERT=$(printf fake-cert | shasum -a 1 | awk '{ print $1 }')
unset FOXPIN_SIGN_IDENTITY FOXPIN_NOTARY_PROFILE
git config --local foxpin.signIdentity "$FIXTURE_CERT"
git config --local foxpin.notaryProfile fixture
export LOG="$work/operations"
cat > stubs/mock <<'EOF'
#!/bin/bash
set -eu
tool=$(basename "$0")
case "$tool $*" in
  'security '*) echo "1) $FIXTURE_CERT \"${SIGNER:-Developer ID Application}: Fixture\"" ;;
  'gh api '*'/commits/main '*) echo "${MAIN:-$SHA}" ;;
  'gh api '*"/actions/workflows/checks.yml/runs?branch=main&event=push&head_sha=$SHA&per_page=1 "*) echo "${CHECKS:-success}" ;;
  'gh api '*'/git/matching-refs/'*) echo "${REF:-}" ;;
  'gh api '*'/git/ref/tags/'*) echo "$SHA" ;;
  'gh api '*'/releases/latest --jq .tag_name') echo v1.2.2 ;;
  'gh api '*'/contents/Resources/Info.plist?ref=v1.2.2 '*)
    cat "$TEST_ROOT/previous.plist" ;;
  'gh api '*'/releases/latest '*) echo https://github.com/JhumanJ/foxpin/releases/tag/v1.2.3 ;;
  'gh api '*'/releases?'*)
    if grep -q '^create$' "$LOG"; then
      files=(Foxpin.dmg Foxpin.dmg.sha256)
      if [[ -z ${BAD_UPLOAD:-} ]]; then files+=(appcast.xml); fi
      shasum -a 256 "${files[@]}" | awk '{print $2 " sha256:" $1}'
    fi ;;
  'gh release create v1.2.3 Foxpin.dmg Foxpin.dmg.sha256 appcast.xml '*--draft*--notes-file*)
    grep -Fq 'Support for <updates> & résumé.' "${!#}"
    echo create >> "$LOG" ;;
  'gh release edit v1.2.3 '*--draft=false*--latest*) echo publish >> "$LOG" ;;
  'codesign -dv '*)
    echo 'Authority=Developer ID Application: Fixture'
    echo 'Timestamp=fixture'
    echo 'flags=0x10000(runtime)'
    echo "Identifier=net.nahum.foxpin.dmg.$SHA" ;;
  'codesign -d --extract-certificates='*) printf fake-cert > "${2#*=}0" ;;
  'hdiutil attach -nobrowse -readonly -noautoopen -mountpoint '*)
    touch "$LOG.mounted"
    mkdir -p "$6/Foxpin.app/Contents"
    plist="$6/Foxpin.app/Contents/Info.plist"
    cp "$6/../source/Resources/Info.plist" "$plist"
    plutil -replace FoxpinDistribution -bool "${DISTRIBUTION:-true}" "$plist"
    plutil -replace SURequireSignedFeed -bool "${SIGNED_FEED:-true}" "$plist"
    plutil -replace SUFeedURL -string "${FEED_URL:-https://github.com/JhumanJ/foxpin/releases/latest/download/appcast.xml}" "$plist" ;;
  'hdiutil detach -quiet '*) rm "$LOG.mounted" ;;
  'spctl --assess --type execute -vv '*'/Foxpin.app') test -e "$LOG.mounted" && test -z "${REJECT_APP:-}" || exit 1 ;;
  'codesign --verify '*|'codesign --timestamp '*|'hdiutil verify '*|'spctl --assess --type open '*) ;;
  'xcrun notarytool submit '*" --keychain-profile fixture --wait --output-format json")
    echo notary >> "$LOG"
    printf '{"status":"%s"}\n' "${STATUS:-Accepted}" ;;
  'xcrun stapler staple '*) echo stapled >> "$3" ;;
  'xcrun stapler validate '*) grep -q '^stapled$' "$3" ;;
  'swift package --force-resolved-versions resolve')
    dir=.build/artifacts/source/Sparkle/bin
    mkdir -p "$dir"
    for cmd in sign_update generate_keys; do ln -s "$TEST_ROOT/stubs/mock" "$dir/$cmd"; done ;;
  'generate_keys --account net.nahum.foxpin -p') echo "${SPARKLE_KEY:-fixture}" ;;
  'sign_update --account net.nahum.foxpin -p '*Foxpin.dmg)
    grep -q '^stapled$' "$4"
    echo signed-dmg >> "$LOG"
    shasum -a 256 "$4" | awk '{print $1}' ;;
  'sign_update --account net.nahum.foxpin '*'/appcast.xml')
    if [[ $3 == --verify ]]; then
      test -z "${REJECT_XML:-}"
      shasum -a 256 "$4" | awk '{print $1}' | cmp - "$LOG.feed"
    else
      echo signed-xml >> "$LOG"
      shasum -a 256 "$3" | awk '{print $1}' > "$LOG.feed"
    fi ;;
  'sign_update --account net.nahum.foxpin --verify '*Foxpin.dmg' '*)
    test -z "${REJECT_DMG:-}"
    test "$5" = "$(shasum -a 256 "$4" | awk '{print $1}')" ;;
  *) echo "Unexpected command: $tool $*" >&2; exit 1 ;;
esac
EOF
chmod +x stubs/mock
for tool in gh security codesign xcrun hdiutil spctl swift; do ln -s mock "stubs/$tool"; done
export PATH="$work/stubs:/usr/bin:/bin:/usr/sbin:/sbin"
: > "$LOG"
reject() {
  if env "$@" scripts/release.sh --publish > result 2>&1 || grep -q '^publish$' "$LOG"; then
    cat result >&2
    echo "Unexpected publication for $*" >&2
    exit 1
  fi
}
reject SIGNER='Apple Development'
reject FOXPIN_SIGN_IDENTITY=-
reject MAIN=other
reject CHECKS=failure
reject CHECKS=pending
reject REF=refs/tags/v1.2.3
test ! -s "$LOG"
reject STATUS=Invalid
reject REJECT_APP=1
test ! -e "$LOG.mounted"
test ! -e build/releases/v1.2.3
: > "$LOG"
scripts/release.sh
test "$(cat "$LOG")" = "$(printf 'notary\nsigned-dmg\nsigned-xml')"
test ! -e "$LOG.mounted"
xml=build/releases/v1.2.3/appcast.xml
grep -Fq 'https://github.com/JhumanJ/foxpin/releases/download/v1.2.3/Foxpin.dmg' "$xml"
grep -Fq '<sparkle:version>10</sparkle:version>' "$xml"
grep -Fq '<sparkle:shortVersionString>1.2.3</sparkle:shortVersionString>' "$xml"
grep -Fq '<sparkle:bundleIdentifier>net.nahum.foxpin</sparkle:bundleIdentifier>' "$xml"
grep -Fq 'Support for &lt;updates&gt; &amp; résumé.' "$xml"
: > "$LOG"
reject SPARKLE_KEY=other
reject DISTRIBUTION=false
reject SIGNED_FEED=false
reject FEED_URL=https://example.com/appcast.xml
reject REJECT_DMG=1
reject REJECT_XML=1
reject REJECT_PROBE=1
test ! -e "$LOG.mounted"
plutil -replace CFBundleVersion -string 10 previous.plist
reject
plutil -replace CFBundleVersion -string 9 previous.plist
plutil -replace SUPublicEDKey -string other previous.plist
reject
plutil -remove SUPublicEDKey previous.plist
# Simulate a validly signed but stale feed. The previous release had no Sparkle key.
mv "$xml" original.xml
reject
sed 's/v1.2.3\//v1.2.2\//g' original.xml > "$xml"
shasum -a 256 "$xml" | awk '{print $1}' > "$LOG.feed"
reject
mv original.xml "$xml"
shasum -a 256 "$xml" | awk '{print $1}' > "$LOG.feed"
test ! -s "$LOG"
reject BAD_UPLOAD=1
test "$(tail -1 "$LOG")" = create
: > "$LOG"
scripts/release.sh --publish
test "$(cat "$LOG")" = "$(printf 'create\npublish')"
: > "$LOG"
echo tampered >> build/releases/v1.2.3/Foxpin.dmg
reject
test ! -s "$LOG"
# The maintainer can also generate and publish directly in a single invocation.
mv build/releases/v1.2.3 tampered-candidate
scripts/release.sh --publish
test "$(cat "$LOG")" = "$(printf 'notary\nsigned-dmg\nsigned-xml\ncreate\npublish')"
echo 'Release safeguards passed with simulated Apple, Sparkle and GitHub responses.'
