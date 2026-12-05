#!/bin/bash
# Builds Shotpad.app into ./build.noindex. With --install, replaces /Applications/Shotpad.app and launches it.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="build.noindex/Shotpad.app" # .noindex keeps Spotlight from listing a second copy
VERSION="1.0.1"

swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Shotpad "$APP/Contents/MacOS/Shotpad"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>ko</string>
    </array>
    <key>CFBundleIdentifier</key>
    <string>dev.micheal.Shotpad</string>
    <key>CFBundleName</key>
    <string>Shotpad</string>
    <key>CFBundleDisplayName</key>
    <string>Shotpad</string>
    <key>CFBundleExecutable</key>
    <string>Shotpad</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSDesktopFolderUsageDescription</key>
    <string>Shotpad shows the screenshots in your screenshot folder (by default ~/Desktop/screenshot).</string>
    <key>NSDocumentsFolderUsageDescription</key>
    <string>Shotpad shows the screenshots in the folder you chose.</string>
    <key>NSDownloadsFolderUsageDescription</key>
    <string>Shotpad shows the screenshots in the folder you chose.</string>
</dict>
</plist>
EOF

# A real signing identity keeps the app's identity the same across builds, so macOS remembers
# the Desktop-folder permission (the default screenshot folder is ~/Desktop/screenshot). Set
# SHOTPAD_SIGN_IDENTITY to choose one; otherwise the first Apple Development certificate is used,
# or an ad-hoc signature without one (which macOS treats as a new app on every build).
IDENTITY="${SHOTPAD_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Apple Development/ { print $2; exit }')}"
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "Built $APP${IDENTITY:+ (signed with a development certificate)}"

if [[ "${1:-}" == "--install" ]]; then
    DEST="/Applications/Shotpad.app"
    pkill -TERM -x Shotpad 2>/dev/null || true
    for _ in {1..20}; do pgrep -x Shotpad >/dev/null || break; sleep 0.1; done
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched $DEST"
fi
