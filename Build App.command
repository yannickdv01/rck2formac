#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
BUILD_DIR="$PROJECT_DIR/.build-app"
MODULE_CACHE="$BUILD_DIR/module-cache"
PACKAGE_CACHE="$BUILD_DIR/package-cache"
APP_DIR="$PROJECT_DIR/dist/Race Calibration Studio.app"

# Use the full Xcode SDK and its SwiftUI compiler plugins.
XCODE_DIR="$(/usr/bin/xcode-select --print-path 2>/dev/null || true)"
if [[ -z "$XCODE_DIR" || ! -x "$XCODE_DIR/usr/bin/xcodebuild" ]]; then
  XCODE_DIR="/Applications/Xcode.app/Contents/Developer"
fi

if [[ ! -x "$XCODE_DIR/usr/bin/xcodebuild" ]]; then
  print -u2 "Building this app requires full Xcode. Install Xcode in /Applications or set DEVELOPER_DIR to your Xcode installation."
  exit 1
fi
export DEVELOPER_DIR="$XCODE_DIR"

mkdir -p "$MODULE_CACHE" "$PACKAGE_CACHE"

export CLANG_MODULE_CACHE_PATH="$MODULE_CACHE"
export SWIFTPM_MODULECACHE_OVERRIDE="$MODULE_CACHE"
export SWIFTPM_PACKAGECACHE_PATH="$PACKAGE_CACHE"

BUILD_ARGS=(
  --disable-sandbox
  --package-path "$PROJECT_DIR"
  --scratch-path "$BUILD_DIR"
  --configuration release
)
/usr/bin/xcrun swift build "${BUILD_ARGS[@]}" --product RaceCalibrationStudio
BIN_DIR="$(/usr/bin/xcrun swift build "${BUILD_ARGS[@]}" --show-bin-path)"

mkdir -p "$APP_DIR/Contents/MacOS"
cp "$BIN_DIR/RaceCalibrationStudio" "$APP_DIR/Contents/MacOS/RaceCalibrationStudio"
cp "$PROJECT_DIR/Support/Info.plist" "$APP_DIR/Contents/Info.plist"
chmod +x "$APP_DIR/Contents/MacOS/RaceCalibrationStudio"
codesign --force --deep --sign - "$APP_DIR"

echo
echo "Built: $APP_DIR"
echo "You can now double-click the app in the dist folder."
open -R "$APP_DIR"
