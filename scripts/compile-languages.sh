#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dest=${1:-build/Localizations}
python3 scripts/check-languages.py
mkdir -p "$dest"
for catalog in Localizable InfoPlist; do
  xcrun xcstringstool compile "Resources/$catalog.xcstrings" --output-directory "$dest" --serialization-format binary
done
python3 scripts/check-languages.py "$dest"
