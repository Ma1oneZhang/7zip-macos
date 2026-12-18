#!/usr/bin/env bash
# Builds the SwiftUI app (App/) and assembles dist/SevenZip.app with the bundled 7zz engine.
# Usage: scripts/build_app.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"

# Some Command Line Tools installations (macOS 27 SDK) declare SwiftUI's @State etc.
# as external macros whose plugin ships only with full Xcode. When that plugin is
# missing, fall back to the newest installed SDK that still uses property wrappers.
SDK_FLAG=()
SDK_PATH="$(xcrun --show-sdk-path 2>/dev/null || true)"
SWIFTC_BIN="$(xcrun --find swiftc 2>/dev/null || true)"
PLUGIN_DIR=""
if [[ -n "$SWIFTC_BIN" ]]; then
    PLUGIN_DIR="$(cd "$(dirname "$SWIFTC_BIN")/.." 2>/dev/null && pwd)/lib/swift/host/plugins"
fi
SWIFTUI_IFACE="$SDK_PATH/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface"
if [[ -f "$SWIFTUI_IFACE" ]] && grep -q "macro State" "$SWIFTUI_IFACE" 2>/dev/null && [[ ! -f "$PLUGIN_DIR/libSwiftUIMacros.dylib" ]]; then
    for sdk in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX*.sdk 2>/dev/null | sort -Vr); do
        IFACE="$sdk/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface"
        if [[ -f "$IFACE" ]] && ! grep -q "macro State" "$IFACE" 2>/dev/null; then
            SDK_FLAG=(--sdk "$sdk")
            echo "note: using SDK $(basename "$sdk") (SwiftUI macro plugin is not available in Command Line Tools)"
            break
        fi
    done
fi

if [[ ! -x Vendor/7zz ]]; then
    scripts/fetch_7zz.sh
fi

if [[ ! -f Resources/AppIcon.icns ]]; then
    swift Tools/make_icon.swift Resources/AppIcon.icns
fi

swift build --package-path App -c "$CONFIG" ${SDK_FLAG[@]+"${SDK_FLAG[@]}"}
BIN_DIR="$(swift build --package-path App -c "$CONFIG" ${SDK_FLAG[@]+"${SDK_FLAG[@]}"} --show-bin-path)"

APP="dist/SevenZip.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"

cp "$BIN_DIR/SevenZipMac" "$APP/Contents/MacOS/SevenZipMac"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
cp Vendor/7zz "$APP/Contents/Resources/bin/7zz"
cp Vendor/License.txt "$APP/Contents/Resources/7-Zip-License.txt"
chmod +x "$APP/Contents/MacOS/SevenZipMac" "$APP/Contents/Resources/bin/7zz"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Ad-hoc signing is enough for local use (not notarized).
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc codesign failed"

echo "Built $APP"
echo "Run it with: open \"$APP\""
