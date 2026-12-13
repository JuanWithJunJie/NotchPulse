#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NotchPulse"
BUILD_DIR="$ROOT_DIR/.build/release"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

echo "🔨 Building $APP_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release

echo "📦 Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [ -f "$ROOT_DIR/brand/AppIcon.icns" ]; then
    cp "$ROOT_DIR/brand/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

if [ -f "$ROOT_DIR/scripts/claude-hook.sh" ]; then
    cp "$ROOT_DIR/scripts/claude-hook.sh" "$APP_BUNDLE/Contents/Resources/claude-hook.sh"
    chmod +x "$APP_BUNDLE/Contents/Resources/claude-hook.sh"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>NotchPulse</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.juanwithjunjie.notchpulse</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchPulse</string>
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
    <key>NSAppleEventsUsageDescription</key>
    <string>NotchPulse 需要通过 Apple Events 激活并跳转到对应的 iTerm2 / IDE 窗口。</string>
</dict>
</plist>
EOF

# Ad-hoc sign so macOS allows smooth local execution
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

# Refresh macOS Finder/LaunchServices icon registration
touch "$APP_BUNDLE"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" >/dev/null 2>&1 || true

# Sync to /Applications/NotchPulse.app so Launchpad, Spotlight, and Dock always stay up to date
INSTALL_BUNDLE="/Applications/$APP_NAME.app"
if [ -w "/Applications" ]; then
    echo "📲 Installing to $INSTALL_BUNDLE..."
    rm -rf "$INSTALL_BUNDLE"
    ditto "$APP_BUNDLE" "$INSTALL_BUNDLE"
    touch "$INSTALL_BUNDLE"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_BUNDLE" >/dev/null 2>&1 || true
fi

echo "✅ Done! App bundle created at:"
echo "   $APP_BUNDLE"
[ -d "$INSTALL_BUNDLE" ] && echo "   $INSTALL_BUNDLE"
echo ""
echo "🚀 Launch with: open \"$INSTALL_BUNDLE\""
