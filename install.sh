#!/bin/bash
# Builds Boresh and installs it. Run it again after `git pull` to update.
# INSTALL_DIR=<folder> installs somewhere other than /Applications.
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "error: $*" >&2; exit 1; }

[[ "$(uname)" == Darwin ]] || fail "Boresh runs on macOS only."
(( $(sw_vers -productVersion | cut -d. -f1) >= 15 )) || fail "Boresh needs macOS 15 or later."
xcodebuild -version >/dev/null 2>&1 ||
    fail "Xcode is needed (the Command Line Tools are not enough). Install it from the App Store and open it once."
command -v xcodegen >/dev/null || fail "XcodeGen is needed: brew install xcodegen"

app="${INSTALL_DIR:-/Applications}/Boresh.app"

echo "Building Boresh. This can take a few minutes."
xcodegen -q
xcodebuild -project Boresh.xcodeproj -scheme Boresh -configuration Release \
    -derivedDataPath build -quiet build

# Checked after the build, in case the app was opened while it ran.
! pgrep -f "$app/Contents/MacOS/Boresh" >/dev/null || fail "Quit Boresh, then run this again."

mkdir -p "$(dirname "$app")"
rm -rf "$app"
ditto build/Build/Products/Release/Boresh.app "$app"
echo "Installed $app"

# The app looks for codex in a login shell, so look the same way.
/bin/zsh -lc 'command -v codex' >/dev/null 2>&1 ||
    echo "warning: the codex CLI was not found. Install it and sign in before using Find Clips."
/bin/zsh -lc 'command -v yt-dlp' >/dev/null 2>&1 ||
    echo "warning: yt-dlp was not found, so YouTube links will not work: brew install yt-dlp"
