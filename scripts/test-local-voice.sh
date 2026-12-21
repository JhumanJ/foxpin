#!/bin/bash
# Opt-in check. ~630 MB of public Core ML weights and four synthetic utterances.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/Foxpin.app"
bin="$app/Contents/Helpers/foxpin"
test -x "$bin" || { echo "Exécutez scripts/build-app.sh" >&2; exit 2; }
voice_home=$(mktemp -d "/tmp/.foxpin-voice.XXXXXXXX")
trap 'rm -rf "$voice_home"' EXIT
export FOXPIN_HOME="$voice_home" FOXPIN_TEST_LOCAL_VOICE=1
say -v Thomas -r 155 -o "$voice_home/1.aiff" "Ce bouton-là."
say -v Thomas -r 155 -o "$voice_home/2.aiff" "Je veux le descendre ici."
say -v Thomas -r 155 -o "$voice_home/3.aiff" "Et pour le style, inspire-toi de ça."
say -v Thomas -r 155 -o "$voice_home/4.aiff" "Au survol, j’aimerais le même genre de tooltip qu’ici."
swift test --filter frenchLocalTake
id=$(cat "$voice_home/session-id")
"$bin" inspect "$id" 1 --components | grep -q 'PublishActions.vue:42:7'
test "$("$bin" screenshot "$id" 2)" -ef "$voice_home/sessions/$id/captures/2.png"
"$bin" transcribe "$voice_home/sessions/$id/audio.m4a" --local --json > "$voice_home/words.json"
python3 - "$voice_home/words.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    spans = json.load(f)
assert any("bouton" in span["text"].lower() for span in spans)
assert sum(len(span.get("words", [])) for span in spans) > 10
print("CLI local · retranscription M4A, composant et capture ciblée vérifiés")
PY
FOXPIN_TEST_MODEL_REMOVAL=1 swift test --skip-build --filter removeLoadedParakeet
