#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export FOXPIN_LANGUAGE=fr FOXPIN_TEST_WEBKIT=1
scripts/test-release.sh
scripts/compile-languages.sh build/Localizations
scripts/test-web.sh
swift build --product foxpin
export FOXPIN_FIXTURE_ROOT="$PWD/build/Exemple"
# Several timing tests share MainActor. Isolate their wall-clock budgets from unrelated suites.
swift test --no-parallel
python3 scripts/test-model-cancellation.py
bin=$(swift build --show-bin-path)
python3 scripts/cli_test.py "$bin/foxpin" "$FOXPIN_FIXTURE_ROOT"
node Fixtures/Web/CheckSkill.cjs "$bin/foxpin"
git diff --check
git diff --cached --check
