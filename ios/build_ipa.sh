#!/usr/bin/env bash
set -euo pipefail

# Builds Bindaas Bro Player for iOS (requires full Xcode installed on macOS).
# Outputs an unsigned .ipa suitable for Sideloadly / AltStore or Archive via Xcode.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$SCRIPT_DIR/BindaasBroPlayer.xcodeproj"
SCHEME="BindaasBroPlayer"
BUILD_DIR="$SCRIPT_DIR/build"
OUT_IPA="$SCRIPT_DIR/Bindaas-Bro-Player-v3.5.2-unsigned.ipa"

if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Error: Full Xcode is required (currently only Command Line Tools are active)."
  echo "Install Xcode from the Mac App Store, then run:"
  echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
  exit 1
fi

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

if [ -f "$SCRIPT_DIR/Podfile" ] && command -v pod >/dev/null 2>&1; then
  echo "Installing CocoaPods dependencies (MobileVLCKit)..."
  (cd "$SCRIPT_DIR" && pod install)
fi

echo "Building $SCHEME (Release, iphoneos, unsigned)..."
if [ -d "$SCRIPT_DIR/BindaasBroPlayer.xcworkspace" ]; then
  xcodebuild \
    -workspace "$SCRIPT_DIR/BindaasBroPlayer.xcworkspace" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_IDENTITY="" \
    clean build
else
  xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination "generic/platform=iOS" \
    -derivedDataPath "$BUILD_DIR/DerivedData" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_IDENTITY="" \
    clean build
fi

APP_PATH="$BUILD_DIR/DerivedData/Build/Products/Release-iphoneos/BindaasBroPlayer.app"
if [ ! -d "$APP_PATH" ]; then
  echo "Error: Expected .app not found at $APP_PATH"
  exit 1
fi

rm -rf "$BUILD_DIR/Payload" "$OUT_IPA"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$OUT_IPA" Payload)

echo "Done! Unsigned IPA created at:"
echo "  $OUT_IPA"
