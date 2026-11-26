#!/bin/bash
# Builds RedNight.app (universal: Apple Silicon + Intel) into ./build
#   ./build.sh            build only
#   ./build.sh --install  build and copy to ~/Applications
#   ./build.sh --zip      build and create build/RedNight.zip for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

APP=build/RedNight.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  echo "Compiling ($arch)…"
  swiftc -O -parse-as-library \
    -target "$arch-apple-macos13.0" \
    Sources/*.swift \
    -o "build/RedNight-$arch"
done
lipo -create -output "$APP/Contents/MacOS/RedNight" build/RedNight-arm64 build/RedNight-x86_64
rm build/RedNight-arm64 build/RedNight-x86_64

cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built $APP"

case "${1:-}" in
  --install)
    mkdir -p "$HOME/Applications"
    pkill -x RedNight 2>/dev/null || true
    rm -rf "$HOME/Applications/RedNight.app"
    cp -R "$APP" "$HOME/Applications/"
    echo "Installed to ~/Applications/RedNight.app"
    ;;
  --zip)
    ditto -c -k --keepParent "$APP" build/RedNight.zip
    echo "Created build/RedNight.zip"
    ;;
esac
