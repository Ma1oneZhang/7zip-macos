#!/usr/bin/env bash
# Runs the SevenZipCore unit and integration tests (Swift Testing).
set -euo pipefail
cd "$(dirname "$0")/.."
swift test "$@"
