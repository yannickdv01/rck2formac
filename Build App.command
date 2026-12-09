#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
BUILD_DIR="$PROJECT_DIR/.build-app"
MODULE_CACHE="$BUILD_DIR/module-cache"
PACKAGE_CACHE="$BUILD_DIR/package-cache"
APP_DIR="$PROJECT_DIR/dist/Race Calibration Studio.app"

mkdir -p "$MODULE_CACHE" "$PACKAGE_CACHE"

export CLANG_MODULE_CACHE_PATH="$MODULE_CACHE"
export SWIFTPM_MODULECACHE_OVERRIDE="$MODULE_CACHE"
export SWIFTPM_PACKAGECACHE_PATH="$PACKAGE_CACHE"

swift build \
  --disable-sandbox \
  --package-path "$PROJECT_DIR" \
  --scratch-path "$BUILD_DIR" \
  --configuration release \
  --product RaceCalibrationStudio

BIN_DIR="$(swift build \
  --disable-sandbox \
  --package-path "$PROJECT_DIR" \
  --scratch-path "$BUILD_DIR" \
  --configuration release \
  --show-bin-path)"

mkdir -p "$APP_DIR/Contents/MacOS"
cp "$BIN_DIR/RaceCalibrationStudio" "$APP_DIR/Contents/MacOS/RaceCalibrationStudio"
cp "$PROJECT_DIR/Support/Info.plist" "$APP_DIR/Contents/Info.plist"
chmod +x "$APP_DIR/Contents/MacOS/RaceCalibrationStudio"
codesign --force --deep --sign - "$APP_DIR"

echo
echo "Built: $APP_DIR"
echo "You can now double-click the app in the dist folder."
open -R "$APP_DIR"
