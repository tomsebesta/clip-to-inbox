#!/bin/bash
# Runs the tests. Uses private, named pasteboards only: your clipboard is not touched.
set -euo pipefail
cd "$(dirname "$0")"
swift build --product ClipItTests 2>&1 | grep -Ev "ld: warning: search path" || true
"$(swift build --show-bin-path)/ClipItTests"
