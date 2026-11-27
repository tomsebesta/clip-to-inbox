#!/bin/bash
# Runs the tests. Uses private, named pasteboards only: your clipboard is not touched.
set -euo pipefail
cd "$(dirname "$0")"
# Exit status of swift build itself, not of the filter: a failed build must stop here,
# otherwise the binary from the previous build would run.
if ! out="$(swift build --product ClipItTests 2>&1)"; then
    printf '%s\n' "$out" | grep -Ev "ld: warning: search path" >&2 || true
    echo "Build failed." >&2
    exit 1
fi
printf '%s\n' "$out" | grep -Ev "ld: warning: search path" || true
"$(swift build --show-bin-path)/ClipItTests"
