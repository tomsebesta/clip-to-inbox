#!/bin/bash
# Builds the menu bar app and puts it in ~/Applications.
# Needs only the Command Line Tools (xcode-select --install). No sudo.
#
#   ./build.sh                     build into ~/Applications
#   INSTALL_DIR=/some/dir ./build.sh   build somewhere else
set -euo pipefail
cd "$(dirname "$0")"

# shellcheck source=config.env
source ./config.env

INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
BUNDLE_ID="${BUNDLE_PREFIX}.${APP_SLUG}"
REPO_URL="https://github.com/${GITHUB_USER}/${APP_SLUG}"
EXECUTABLE="${APP_NAME// /}"
APP="${INSTALL_DIR}/${APP_NAME}.app"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Command Line Tools are missing. Run: xcode-select --install" >&2
    exit 1
fi

echo "Building ${APP_NAME} ${APP_VERSION}..."
# Exit status of swift build itself, not of the filter: a failed build must stop here,
# otherwise the binary from the previous build would run.
if ! out="$(swift build -c release --product ClipIt 2>&1)"; then
    printf '%s\n' "$out" | grep -Ev "ld: warning: search path" >&2 || true
    echo "Build failed." >&2
    exit 1
fi
printf '%s\n' "$out" | grep -Ev "ld: warning: search path" || true
BIN="$(swift build -c release --show-bin-path)/ClipIt"
if [ ! -x "$BIN" ]; then
    echo "Build failed." >&2
    exit 1
fi

mkdir -p "$INSTALL_DIR"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$EXECUTABLE"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleExecutable</key><string>${EXECUTABLE}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
    <key>CFBundleVersion</key><string>${APP_VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>AppTagline</key><string>${APP_TAGLINE}</string>
    <key>AppAuthor</key><string>${APP_AUTHOR:-}</string>
    <key>AppAuthorURL</key><string>${APP_AUTHOR_URL:-}</string>
    <key>AppRepositoryURL</key><string>${REPO_URL}</string>
    <key>NSDownloadsFolderUsageDescription</key><string>${APP_NAME} saves your clipboard as files in this folder.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>${APP_NAME} saves your clipboard as files in this folder.</string>
    <key>NSDesktopFolderUsageDescription</key><string>${APP_NAME} saves your clipboard as files in this folder.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough to run on your own Mac, no Apple Developer account needed.
codesign --force --sign - "$APP"

echo ""
echo "Done: $APP"
echo "Start it:            open \"$APP\""
echo "Launch at login:     \"$APP/Contents/MacOS/$EXECUTABLE\" --enable-login"
echo "Change the folder:   defaults write ${BUNDLE_ID} folder ~/path/to/folder"
