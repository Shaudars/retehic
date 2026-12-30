#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
APP_BUNDLE="$SCRIPT_DIR/retehic.app"
APP_MACOS_DIR="$APP_BUNDLE/Contents/MacOS"
APP_RESOURCES_DIR="$APP_BUNDLE/Contents/Resources"
mkdir -p "$APP_MACOS_DIR" "$APP_RESOURCES_DIR"

# Remove legacy bundle if present
if [[ -d "$SCRIPT_DIR/OSINTCanva.app" ]]; then
  rm -rf "$SCRIPT_DIR/OSINTCanva.app"
fi

SDK_PATH="${SDK_PATH:-/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk}"

APP_VERSION="${RETEHIC_VERSION:-}"
if [[ -z "$APP_VERSION" && -f "$SCRIPT_DIR/VERSION" ]]; then
  APP_VERSION="$(tr -d '[:space:]' < "$SCRIPT_DIR/VERSION")"
fi
if [[ -n "$APP_VERSION" && -f "$APP_BUNDLE/Contents/Info.plist" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${RETEHIC_BUILD_NUMBER:-$APP_VERSION}" "$APP_BUNDLE/Contents/Info.plist" 2>/dev/null || true
fi

echo "Building retehic ${APP_VERSION:-dev}..."
swiftc \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macosx14.0 \
  -module-cache-path /tmp/swift-module-cache \
  -parse-as-library \
  -O \
  -whole-module-optimization \
  "$SCRIPT_DIR"/Sources/OSINTCanva/*.swift \
  -o "$APP_MACOS_DIR/retehic"

if [[ -d "$SCRIPT_DIR/OSINTcanva.icon" ]]; then
  echo "Packaging Dark Mode app icon from OSINTcanva.icon..."
  rm -rf "$APP_RESOURCES_DIR/OSINTcanva.icon"
  cp -R "$SCRIPT_DIR/OSINTcanva.icon" "$APP_RESOURCES_DIR/OSINTcanva.icon"

  ICONSET_TMP="/tmp/retehic.iconset"
  if [[ "$(uname -m)" == "arm64" ]]; then
    "$APP_MACOS_DIR/retehic" --generate-icon "$ICONSET_TMP" "$APP_BUNDLE"
  else
    ICONGEN_MAIN="/tmp/retehic_icongen_main.swift"
    cat > "$ICONGEN_MAIN" <<'EOF'
import AppKit
import Foundation

@main
enum IconGenMain {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count >= 3 {
            try AppIconRenderer.writeIconset(to: URL(fileURLWithPath: args[1]))
            if let icon = AppIconRenderer.renderIcon(size: 1024) {
                NSWorkspace.shared.setIcon(icon, forFile: args[2], options: [])
            }
        }
    }
}
EOF
    swiftc \
      -sdk "$SDK_PATH" \
      -target "$(uname -m)-apple-macosx14.0" \
      -module-cache-path /tmp/swift-module-cache-host \
      -parse-as-library \
      "$SCRIPT_DIR/Sources/OSINTCanva/AppIconRenderer.swift" \
      "$ICONGEN_MAIN" \
      -o /tmp/retehic-icongen
    /tmp/retehic-icongen "$ICONSET_TMP" "$APP_BUNDLE"
  fi
  /usr/bin/iconutil -c icns "$ICONSET_TMP" -o "$APP_RESOURCES_DIR/AppIcon.icns" 2>/dev/null || true
  touch "$APP_BUNDLE"
fi

echo "Built successfully: $APP_BUNDLE"
