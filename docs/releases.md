# Publish Foxpin for macOS

Use the maintainer’s Apple silicon Mac. The Apple and Sparkle signing keys and the credentials for [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) stay in the local Keychain. Neither GitHub Actions nor Coolify needs access to them.

## Prepare the Mac

1. Install full Xcode with Swift 6.2 or newer and sign into the GitHub CLI with write access to `JhumanJ/foxpin`.
2. Install a valid **Developer ID Application** certificate and its private key from your Apple Developer Program team. Run `security find-identity -v -p codesigning` and copy the 40-character fingerprint from that entry. Apple Development, ad hoc and local signatures are for testing.
3. Create a profile once with `xcrun notarytool store-credentials "Foxpin-notary"`. Enter the requested credentials interactively. Keep passwords and private keys out of the repository, shell history and release notes.

Save the public fingerprint and the Keychain profile name once for this checkout. Replace the example fingerprint. These references stay in the local Git configuration. Never put a private key or password there.

```sh
git config --local foxpin.signIdentity "YOUR_40_CHARACTER_CERTIFICATE_FINGERPRINT"
git config --local foxpin.notaryProfile "Foxpin-notary"
```

The environment variables `FOXPIN_SIGN_IDENTITY` and `FOXPIN_NOTARY_PROFILE` override the local settings when provided.

### Sparkle signing identity

The release script uses the Sparkle tools from the SHA-256 pinned SwiftPM binary. Run `swift package resolve` and check the public key on the signing Mac.

```sh
.build/artifacts/*/Sparkle/bin/generate_keys --account net.nahum.foxpin -p
plutil -extract SUPublicEDKey raw Resources/Info.plist
```

These public values must match. The dedicated Sparkle private key stays in the login Keychain under the account `net.nahum.foxpin`. Keep access to that Keychain when migrating signing machines. A new key would break continuity with installed copies. The script rejects a key change from the previous release. Consult [Sparkle’s key rotation guidance](https://sparkle-project.org/documentation/#rotating-signing-keys) before any planned migration.

## Check the installer locally

Run `scripts/build-app.sh --debug` and `scripts/package.sh --debug`. The latter downloads two hash-pinned Python wheels into a temporary directory to write Finder metadata. They are only needed on the packaging Mac. Packaging requires no Finder automation or user preferences.

Open `build/development/Foxpin.dmg`. Check that the Finder window shows the app at left and the Applications shortcut at right, with a clear arrow and both instructions. Eject the volume without installing this test build. The release script packages the distribution build with the same layout.

## Release in one command

After bumping the version, pushing the reviewed commit to `main` and waiting for GitHub Checks to pass, run `scripts/release.sh --publish` on this Mac. The script builds, signs, notarizes and publishes the latest stable release. The website follows that release without a redeploy. Creating an empty release on GitHub will not build the installer.

## Prepare a candidate

Set the same version in `VERSION`, `Resources/Info.plist` and `Sources/FoxpinCore/Models.swift`. Increment `CFBundleVersion` for the new build. Both numbers must increase relative to the latest stable release. Replace [RELEASE_NOTES.md](../RELEASE_NOTES.md) with short plain text for the new version, shared by GitHub and the in-app alert. Review the changes, run `scripts/test.sh` and make sure the tested commit is on GitHub’s `main` branch with passing checks.

From that commit, run the following command at the repository root.

```sh
scripts/release.sh
```

This command **submits the signed DMG to Apple**. It makes no writes to GitHub. It verifies the successful GitHub Checks run for the exact commit and builds from a temporary archive, excluding uncommitted changes, local signing preferences and development builds. It checks the app and CLI for Developer ID signatures, secure timestamps and hardened runtime. It then signs the disk image, waits for Apple to accept it, staples the ticket and checks both the disk image and the app mounted read-only with Gatekeeper.

After stapling, Sparkle signs the final DMG and the appcast containing the build number, minimum macOS version, release notes and tag-specific DMG URL. An isolated probe uses the bundled Sparkle framework to check the signed feed over loopback as the preceding build. It verifies the detected update and the daily preference without installing anything.

The candidate, checksum and signed `appcast.xml` are saved under `build/releases/v<VERSION>/`. Existing candidates, tags and releases are protected against replacement. Inspect the final image and test the app on a clean Mac before publishing.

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

The script creates a draft for the exact commit with the tag `v<VERSION>`, uploads `Foxpin.dmg`, `Foxpin.dmg.sha256` and `appcast.xml`, verifies all three uploaded digests and checks `main` again. It publishes the draft as the latest stable release and verifies the remote tag and public release URL.

Keep all three filenames unchanged. Installed copies check the [latest signed feed](https://github.com/JhumanJ/foxpin/releases/latest/download/appcast.xml). Each feed points to the immutable DMG for its own tag. The [website](../website/README.md#hosting) detects the first available release within 30 minutes under normal network conditions. The [direct download](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg) then follows the latest stable release automatically. Check the published files from an empty directory.

```sh
for file in Foxpin.dmg Foxpin.dmg.sha256 appcast.xml; do
  curl --fail --location --proto '=https' --remote-name \
    "https://github.com/JhumanJ/foxpin/releases/latest/download/$file"
done
shasum -a 256 -c Foxpin.dmg.sha256
xcrun stapler validate Foxpin.dmg
```

From the matching source checkout, run `scripts/check-update-feed.sh /Volumes/Foxpin/Foxpin.app` with the published DMG mounted to test discovery through the live URL. Pass a local `appcast.xml` as the second argument to repeat the offline check.

## If a check fails

- For an Apple rejection, use `xcrun notarytool history --keychain-profile Foxpin-notary` and `xcrun notarytool log SUBMISSION_ID --keychain-profile Foxpin-notary` with the profile you chose.
- If `main` changed, review the new commit and prepare a fresh candidate. Move the old local candidate aside first.
- If an upload or verification fails, inspect [GitHub Releases](https://github.com/JhumanJ/foxpin/releases) before retrying. An unpublished draft may remain. A connection failure during the final request can also leave a published release awaiting verification. Preserve published tags and use a new version for corrections.
