#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test -c release --filter tenMinuteTake
