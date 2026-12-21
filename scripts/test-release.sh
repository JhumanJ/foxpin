#!/bin/bash
# Exercise the release decisions offline. Only git and local file tools are real.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/foxpin-release-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/scripts" "$work/stubs"
cp scripts/release.sh "$work/scripts/"
cd "$work"
echo 1.2.3 > VERSION
cat > scripts/build-app.sh <<'EOF'
#!/bin/bash
set -eu
test "$FOXPIN_DISTRIBUTION" = 1
mkdir build
EOF
cat > scripts/package.sh <<'EOF'
#!/bin/bash
echo fixture > build/Foxpin.dmg
EOF
chmod +x scripts/*.sh
git init -q
git add scripts VERSION
git -c user.email=test@example.com -c user.name=Fixture -c commit.gpgsign=false commit -qm fixture
export SHA=$(git rev-parse HEAD)
export FOXPIN_SIGN_IDENTITY=$(printf fake-cert | shasum -a 1 | awk '{ print $1 }')
export FOXPIN_NOTARY_PROFILE=fixture
export LOG="$work/operations"
cat > stubs/mock <<'EOF'
#!/bin/bash
set -eu
tool=$(basename "$0")
case "$tool $*" in
  'security '*) echo "1) $FOXPIN_SIGN_IDENTITY \"${SIGNER:-Developer ID Application}: Fixture\"" ;;
  'gh api '*'/commits/main '*) echo "${MAIN:-$SHA}" ;;
  'gh api '*'/git/matching-refs/'*) echo "${REF:-}" ;;
  'gh api '*'/git/ref/tags/'*) echo "$SHA" ;;
  'gh api '*'/releases/latest '*) echo https://github.com/JhumanJ/foxpin/releases/tag/v1.2.3 ;;
  'gh api '*'/releases?'*)
    if grep -q '^create$' "$LOG"; then
      if [[ ${BAD_UPLOAD:-} ]]; then echo missing; else
        shasum -a 256 Foxpin.dmg Foxpin.dmg.sha256 | awk '{print $2 " sha256:" $1}'
      fi
    fi ;;
  'gh release create v1.2.3 Foxpin.dmg Foxpin.dmg.sha256 '*--draft*) echo create >> "$LOG" ;;
  'gh release edit v1.2.3 '*--draft=false*--latest*) echo publish >> "$LOG" ;;
  'codesign -dv '*)
    echo 'Authority=Developer ID Application: Fixture'
    echo 'Timestamp=fixture'
    echo 'flags=0x10000(runtime)'
    echo "Identifier=net.nahum.foxpin.dmg.$SHA" ;;
  'codesign -d --extract-certificates='*) printf fake-cert > "${2#*=}0" ;;
  'codesign --verify '*|'codesign --timestamp '*|'hdiutil verify '*|'spctl --assess '*) ;;
  'xcrun notarytool submit '*)
    echo notary >> "$LOG"
    printf '{"status":"%s"}\n' "${STATUS:-Accepted}" ;;
  'xcrun stapler '*) ;;
  *) echo "Unexpected command: $tool $*" >&2; exit 1 ;;
esac
EOF
chmod +x stubs/mock
for tool in gh security codesign xcrun hdiutil spctl; do ln -s mock "stubs/$tool"; done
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
reject MAIN=other
reject REF=refs/tags/v1.2.3
test ! -s "$LOG"
reject STATUS=Invalid
test ! -e build/releases/v1.2.3
: > "$LOG"
scripts/release.sh
test "$(cat "$LOG")" = notary
reject BAD_UPLOAD=1
test "$(tail -1 "$LOG")" = create
: > "$LOG"
scripts/release.sh --publish
test "$(cat "$LOG")" = "$(printf 'create\npublish')"
: > "$LOG"
echo tampered >> build/releases/v1.2.3/Foxpin.dmg
reject
test ! -s "$LOG"
echo 'Release safeguards passed with simulated Apple and GitHub responses.'
