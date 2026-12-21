# Foxpin

Foxpin turns dictation and numbered screen markers into feedback for coding agents. It runs on Apple silicon Macs with macOS 14+.

## Project map

- Under `Sources/`, `FoxpinApp` owns the UI, `FoxpinMac` handles capture and permissions, and `FoxpinAudio` handles transcription.
- `FoxpinCore` sanitizes context, stores recordings and composes feedback. `FoxpinCLI` reads local archives. See [foxpin-feedback](Skills/foxpin-feedback/SKILL.md) for the agent workflow.
- Use synthetic fixtures. Preserve older archives, exact export copies and CLI JSON. Only report component names and source locations supported by evidence.

## Development

- Run `scripts/build-app.sh --debug` for an isolated development app and `scripts/test.sh` for the main suite.
- For UI changes, run `scripts/test-ui.sh`. Update all ten translations in `Resources/` when changing user-facing text.
- For [website](website/README.md) changes, run `npm ci && npm test` from `website/`.

## Publish a macOS release

Get explicit approval for the version before publishing. Keep signing keys and notarization credentials in the maintainer’s Mac Keychain. See the [release guide](docs/releases.md) for setup and recovery.

1. Match `VERSION`, `CFBundleShortVersionString` in `Resources/Info.plist` and `Product.version` in `Sources/FoxpinCore/Models.swift`. Increment `CFBundleVersion`.
2. Run `scripts/test.sh`, review the diff and push the tested commit to `main`. Wait for GitHub Checks to pass. The release builds from committed files only.
3. On the signing Mac, run `scripts/release.sh --publish`. It signs, notarizes, checks Gatekeeper and publishes to GitHub. Without `--publish`, it still submits the DMG to Apple.
4. Verify the [latest DMG](https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg) against the local SHA-256 and run `xcrun stapler validate Foxpin.dmg` on the download. The site follows this link automatically. Releases are immutable, so publish fixes under a new version.
