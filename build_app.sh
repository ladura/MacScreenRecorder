#!/bin/zsh
set -euo pipefail

cd "$(dirname "$0")"

if [[ ! -f "AppIcon.icns" ]]; then
    echo "==> Generating AppIcon.icns..."
    swiftc scripts/generate_icon.swift -o scripts/generate_icon
    ./scripts/generate_icon
    rm -f scripts/generate_icon
fi

echo "==> Building MacScreenRecorder (Release)..."
APP_BUNDLE="MacScreenRecorder.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swiftc -O \
    -target arm64-apple-macosx13.0 \
    -sdk "$(xcrun --show-sdk-path)" \
    Sources/MacScreenRecorder/*.swift \
    -o "$MACOS_DIR/MacScreenRecorder"

cp "Info.plist" "$CONTENTS_DIR/Info.plist"
cp "AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
printf "APPL????" > "$CONTENTS_DIR/PkgInfo"

echo "==> Signing $APP_BUNDLE with stable designated requirement..."
codesign --force --deep --sign - \
    -r='designated => identifier "com.local.MacScreenRecorder"' \
    --entitlements Entitlements.plist "$APP_BUNDLE"

echo "==> Creating macOS PKG Installer (MacScreenRecorder-Installer.pkg)..."
PKG_ROOT=".build_pkg_root"
PKG_SCRIPTS=".build_pkg_scripts"
rm -rf "$PKG_ROOT" "$PKG_SCRIPTS" "MacScreenRecorder-Installer.pkg"
mkdir -p "$PKG_ROOT/Applications" "$PKG_SCRIPTS"
cp -R "$APP_BUNDLE" "$PKG_ROOT/Applications/$APP_BUNDLE"

cat << 'EOF' > "$PKG_SCRIPTS/postinstall"
#!/bin/zsh
# Clear any stale cdhash entry in TCC from previous builds so macOS recognizes the newly installed bundle cleanly
/usr/bin/tccutil reset ScreenCapture com.local.MacScreenRecorder >/dev/null 2>&1 || true
exit 0
EOF
chmod +x "$PKG_SCRIPTS/postinstall"

pkgbuild \
    --root "$PKG_ROOT" \
    --scripts "$PKG_SCRIPTS" \
    --identifier "com.local.MacScreenRecorder.pkg" \
    --version "1.0.1" \
    --install-location "/" \
    "MacScreenRecorder-Installer.pkg"

rm -rf "$PKG_ROOT" "$PKG_SCRIPTS"

echo "==> Creating Drag-and-Drop DMG Staging Folder..."
DMG_STAGING="Installer-Disk"
rm -rf "$DMG_STAGING" "MacScreenRecorder-Installer.dmg"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/$APP_BUNDLE"
ln -s /Applications "$DMG_STAGING/Applications"

if hdiutil create -volname "Mac Screen Recorder 4K60" -srcfolder "$DMG_STAGING" -ov -format UDZO "MacScreenRecorder-Installer.dmg" 2>/dev/null; then
    echo "==> Created DMG Installer: $(pwd)/MacScreenRecorder-Installer.dmg"
    rm -rf "$DMG_STAGING"
else
    echo "==> Note: hdiutil requires non-sandboxed execution for DMG creation; PKG installer is ready."
fi

echo "==> Done!"
echo "    App Bundle:    $(pwd)/$APP_BUNDLE"
echo "    PKG Installer: $(pwd)/MacScreenRecorder-Installer.pkg"
