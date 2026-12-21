# Publish Foxpin for macOS

Use the maintainer’s Apple silicon Mac. The signing key and the credentials for [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) stay in the local Keychain. Neither GitHub Actions nor Coolify needs access to them.

## Prepare the Mac

1. Install full Xcode with Swift 6.2 or newer and sign into the GitHub CLI with write access to `JhumanJ/foxpin`.
2. Install a valid **Developer ID Application** certificate and its private key from your Apple Developer Program team. Run `security find-identity -v -p codesigning` and copy the 40-character fingerprint from that entry. Apple Development, ad hoc and local signatures are for testing.
3. Create a profile once with `xcrun notarytool store-credentials "Foxpin-notary"`. Enter the requested credentials interactively. Keep passwords and private keys out of the repository, shell history and release notes.

Set these two variables in the release shell. Replace the example fingerprint.

```sh
export FOXPIN_SIGN_IDENTITY="YOUR_40_CHARACTER_CERTIFICATE_FINGERPRINT"
export FOXPIN_NOTARY_PROFILE="Foxpin-notary"
```

## Prepare a candidate

Set the same version in `VERSION`, `Resources/Info.plist` and `Sources/FoxpinCore/Models.swift`. Increment `CFBundleVersion` for the new build. Review the changes, run `scripts/test.sh` and make sure the tested commit is on GitHub’s `main` branch with passing checks.

From that commit, run the following command at the repository root.

```sh
scripts/release.sh
```

This command **submits the signed DMG to Apple**. It makes no writes to GitHub. It builds a temporary archive of the exact commit, excluding uncommitted changes, local signing preferences and development builds. It checks the app and CLI for Developer ID signatures, secure timestamps and hardened runtime. It then signs the disk image, waits for Apple to accept it, staples the ticket and checks the result with Gatekeeper.

The candidate and checksum are saved under `build/releases/v<VERSION>/`. Existing candidates, tags and releases are protected against replacement. Inspect the final image and test the app on a clean Mac before publishing.

```sh
(
  cd "build/releases/v$(cat VERSION)"
  shasum -a 256 -c Foxpin.dmg.sha256
  xcrun stapler validate Foxpin.dmg
  spctl --assess --type open --context context:primary-signature -vv Foxpin.dmg
  open Foxpin.dmg
)
```

On the mounted image, check `spctl --assess --type execute -vv /Volumes/Foxpin/Foxpin.app`. A change of signing identity can cause macOS to request permissions again.

## Publish the verified build

```sh
scripts/release.sh --publish
```

This is the only mode that writes to GitHub. It rechecks the prepared DMG against the selected certificate, signed commit identifier, ticket and checksum. If no candidate exists, this mode prepares one and proceeds directly to publication.

The script creates a draft for the exact commit with the tag `v<VERSION>`, uploads `Foxpin.dmg` and `Foxpin.dmg.sha256`, verifies both uploaded digests and checks `main` again. It publishes the draft as the latest stable release and verifies the remote tag and public release URL.

Keep both filenames unchanged. The [website](../website/README.md#hosting) detects the first available release within 30 minutes under normal network conditions. The [direct download](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg) then follows the latest stable release automatically. Check the published files from an empty directory.

```sh
for file in Foxpin.dmg Foxpin.dmg.sha256; do
  curl --fail --location --proto '=https' --remote-name \
    "https://github.com/JhumanJ/foxpin/releases/latest/download/$file"
done
shasum -a 256 -c Foxpin.dmg.sha256
xcrun stapler validate Foxpin.dmg
```

## If a check fails

- For an Apple rejection, use `xcrun notarytool history --keychain-profile "$FOXPIN_NOTARY_PROFILE"` and `xcrun notarytool log SUBMISSION_ID --keychain-profile "$FOXPIN_NOTARY_PROFILE"`.
- If `main` changed, review the new commit and prepare a fresh candidate. Move the old local candidate aside first.
- If an upload or verification fails, inspect [GitHub Releases](https://github.com/JhumanJ/foxpin/releases) before retrying. An unpublished draft may remain. A connection failure during the final request can also leave a published release awaiting verification. Preserve published tags and use a new version for corrections.
