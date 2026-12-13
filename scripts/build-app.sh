#!/bin/bash
# Build DynamicNotch.app (universal when the SDK allows it). Requires Xcode or the Command Line Tools.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ ! -f "$ROOT/assets/AppIcon.iconset/icon_512x512@2x.png" || ! -f "$ROOT/assets/demo.gif" ]]; then
  python3 "$ROOT/scripts/generate_assets.py"
fi

APP="$ROOT/dist/DynamicNotch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

SDK="$(xcrun --sdk macosx --show-sdk-path)"
DYLIB="$APP/Contents/Resources/MediaBridge.dylib"
if ! xcrun --sdk macosx clang \
  -dynamiclib \
  -fobjc-arc \
  -arch arm64 -arch x86_64 \
  -mmacosx-version-min=13.0 \
  -isysroot "$SDK" \
  -framework Foundation \
  -O2 \
  -Wall \
  -o "$DYLIB" \
  "$ROOT/native/MediaBridge.m"
then
  echo "Universal MediaBridge build failed; building for the host architecture." >&2
  xcrun --sdk macosx clang \
    -dynamiclib \
    -fobjc-arc \
    -mmacosx-version-min=13.0 \
    -isysroot "$SDK" \
    -framework Foundation \
    -O2 \
    -Wall \
    -o "$DYLIB" \
    "$ROOT/native/MediaBridge.m"
fi

ARCH_ARGS=(--arch arm64 --arch x86_64)
if ! swift build -c release "${ARCH_ARGS[@]}"; then
  echo "Universal Swift build failed; building for the host architecture." >&2
  ARCH_ARGS=()
  swift build -c release
fi
BIN_DIR="$(swift build -c release "${ARCH_ARGS[@]}" --show-bin-path)"
cp "$BIN_DIR/DynamicNotch" "$APP/Contents/MacOS/DynamicNotch"
chmod 755 "$APP/Contents/MacOS/DynamicNotch"

cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/native/bridge.pl" "$APP/Contents/Resources/bridge.pl"
chmod 755 "$APP/Contents/Resources/bridge.pl"
iconutil -c icns "$ROOT/assets/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so Apple Silicon will launch the binary. This is not a Developer ID signature.
codesign --force --sign - "$DYLIB"
codesign --force --sign - "$APP/Contents/MacOS/DynamicNotch"
codesign --force --sign - "$APP"

echo "Built $APP"
lipo -info "$APP/Contents/MacOS/DynamicNotch" || true
lipo -info "$DYLIB" || true
