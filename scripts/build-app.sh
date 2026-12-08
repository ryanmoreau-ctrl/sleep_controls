#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SleepControls"
BUNDLE_ID="com.sleepcontrols.widget"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

INSTALL=false
RUN_AFTER=false

for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=true ;;
        --run) RUN_AFTER=true ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--install] [--run]" >&2
            exit 1
            ;;
    esac
done

echo "==> Building $APP_NAME (release)..."
cd "$ROOT_DIR"
EXTRA_SWIFT_FLAGS=()
if [[ -n "${SWIFT_BUILD_FLAGS:-}" ]]; then
    # shellcheck disable=SC2206
    EXTRA_SWIFT_FLAGS=(${SWIFT_BUILD_FLAGS})
fi
swift build -c release ${EXTRA_SWIFT_FLAGS[@]+"${EXTRA_SWIFT_FLAGS[@]}"} --product "$APP_NAME"
BIN_PATH="$(swift build -c release ${EXTRA_SWIFT_FLAGS[@]+"${EXTRA_SWIFT_FLAGS[@]}"} --show-bin-path)/$APP_NAME"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate AppIcon.icns
TMP_ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$TMP_ICONSET"
swift "$ROOT_DIR/scripts/generate-icon.swift" "$TMP_ICONSET"
if ! iconutil -c icns "$TMP_ICONSET" -o "$RESOURCES_DIR/AppIcon.icns" 2>/dev/null; then
    sips -s format icns "$TMP_ICONSET/icon_512x512@2x.png" --out "$RESOURCES_DIR/AppIcon.icns" >/dev/null
fi
rm -rf "$TMP_ICONSET"

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Sleep Controls</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

TARGET_APP="$APP_BUNDLE"
if $INSTALL; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    TARGET_APP="/Applications/$APP_NAME.app"
fi

echo "==> Done: $TARGET_APP"

if $RUN_AFTER; then
    echo "==> Launching $TARGET_APP..."
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 0.2
    open "$TARGET_APP"
fi
