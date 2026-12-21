#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -s Fixtures/Web/dist/dev.html ]]; then scripts/test-web.sh; fi
scripts/build-app.sh --debug
test_home=$(mktemp -d "$PWD/build/.native-check.XXXXXX")
trap 'rm -rf "$test_home"' EXIT
export FOXPIN_HOME="$test_home/Archives" FOXPIN_SKILL_HOME="$test_home/Agents" FOXPIN_NATIVE_CHECK=1
build/development/Foxpin.app/Contents/MacOS/Foxpin --self-annotation-check
build/development/Foxpin.app/Contents/MacOS/Foxpin --native-check
