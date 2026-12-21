# Contributing to Foxpin

Found a bug? [Open an issue](https://github.com/JhumanJ/foxpin/issues/new/choose) with a small example and the behavior you expected. For sensitive reports, follow the [security policy](SECURITY.md).

## Run a development build

Use an Apple silicon Mac with macOS 14 or newer. Select full Xcode with Swift 6.2+ and install Python 3. The web tests also use Node.js and npm.

```sh
scripts/build-app.sh --debug
open build/development/Foxpin.app
```

The development app uses a separate bundle identifier and archive. A local build can use ad hoc signing. macOS may ask for permissions again after a rebuild. Keep your signing identity and API keys out of Git.

## Test your changes

```sh
scripts/test.sh
```

The script compiles the localization catalogs, runs synthetic Vue and React pages in WebKit, exercises the Swift suites and checks the CLI. The first run downloads dependencies. You can run it without an OpenAI key, microphone or Chrome profile.

For interface changes, run `scripts/test-ui.sh` in a logged-in Mac session. It renders demo data under `build/checks/`. The [manual test guide](docs/acceptance.md) and [architecture notes](docs/architecture.md) are in French.

## Send a pull request

- Keep changes focused. Describe what changed for the person using Foxpin and how you tested it.
- Add a small regression test when fixing a bug. Keep examples synthetic and use reserved domains such as `example.org`.
- For user-facing strings, update the catalogs in `Resources/` and run `python3 scripts/check-languages.py`.
- For archive or CLI changes, check older recordings and JSON output. Flag any change to permissions, network requests or retention.

Please follow our [community guidelines](CODE_OF_CONDUCT.md). Contributions are covered by the [MIT license](LICENSE).
