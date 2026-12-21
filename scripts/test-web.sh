#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
node --check Resources/Inspect.js
(
  cd Fixtures/Web
  if [[ ! -x node_modules/.bin/esbuild || ! -d node_modules/react-dom ]]; then
    npm ci --no-audit --no-fund --ignore-scripts
  fi
  if [[ ! -d react18/node_modules/react-dom ]]; then
    (cd react18 && npm ci --no-audit --no-fund --ignore-scripts)
  fi
  npm run build
  node build-react.mjs
)
mkdir -p build
swiftc -parse-as-library Fixtures/Web/Runner.swift -o build/web-tests
build/web-tests
