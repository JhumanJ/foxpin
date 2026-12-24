#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export FOXPIN_LANGUAGE=fr
scripts/build-app.sh --debug
test_home=$(mktemp -d "$PWD/build/.ui-check.XXXXXX")
trap 'rm -rf "$test_home"' EXIT
export FOXPIN_HOME="$test_home/Archives" FOXPIN_SKILL_HOME="$test_home/Agents"
FOXPIN_FIXTURE_ROOT="$FOXPIN_HOME" swift test --filter writeExample
python3 scripts/test-recovery.py
build/development/Foxpin.app/Contents/MacOS/Foxpin --render-check "$PWD/build/checks"
prompt="$FOXPIN_HOME/sessions/70c45c31-3ecd-49e1-9af0-b44e139783f8/prompt.md"
{ cat "$prompt"; printf '\n'; } | cmp - Fixtures/expected.md
swift scripts/check-paste.swift "$prompt"
for name in shortcuts shortcut-conflict shortcuts-edited clock.arrow.circlepath cursorarrow.rays dark globe lock.shield pill sparkles terminal waveform partial warning processing menu lock.open onboarding access-help capture-help capture-granted drag-ax drag-capture drag-repair drag-repair-compact drag-manual drag-success drag-compact silent ready ready-dark welcome-dark access-dark preparing model-connecting model-downloading model-resume model-installed microphone-setup engine-setup engine-local chrome-window chrome-origin chrome-ready chrome-react chrome-mixed chrome-nuxt setup-capture setup-capture-help setup-chrome setup-chrome-site setup-chrome-disconnected setup-chrome-ready chrome-devtools chrome-vue chrome-runtime site-icons; do
  test -s "build/checks/$name.png"
done
for name in openai-quota openai-success openai-history engine-unsupported microphone-unavailable; do
  test -s "build/checks/$name.png"
done
for name in chrome-inspector chrome-annotation chrome-debugging chrome-approval chrome-disconnected setup-revisit setup-chrome-existing setup-chrome-styles setup-screen-existing setup-screen-voice; do
  test -s "build/checks/$name.png"
done
for name in pill-mini pill-detail pill-silent pill-chrome pill-chrome-suspended setup-configured setup-chrome-only setup-capture-only pill-site chrome-all-sites; do
  test -s "build/checks/$name.png"
done
for language in fr en es de zh-Hans ja pt-BR it ko ru; do
  test -s "build/checks/settings-$language.png"
  test -s "build/checks/pill-settings-$language.png"
  test -s "build/checks/openai-$language.png"
  test -s "build/checks/parakeet-$language.png"
  test -s "build/checks/chrome-guide-$language.png"
  test -s "build/checks/chrome-status-$language.png"
done
