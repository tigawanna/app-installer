#!/usr/bin/env bash
# Builds the release files for this system into dist/, and a console build of the
# same code into bin/ for the smoke test (a Windows window program prints nothing).
set -euo pipefail
cd "$(dirname "$0")/.."

version="${VERSION:-0.0.0}"
cc="${CC_NAME:-cc}"
flags=(-cc "$cc" -prod -skip-unused -d ui_custom_rendering -d "version=$version")
mkdir -p dist bin

case "$(uname -s)" in
  Linux)
    v "${flags[@]}" -cflags -Os -o dist/app-installer-linux-amd64 .
    strip dist/app-installer-linux-amd64
    cp dist/app-installer-linux-amd64 bin/app-installer
    ;;
  Darwin)
    # One file for Intel and Apple silicon.
    v "${flags[@]}" -arch arm64 -cflags '-Os -arch arm64 -mmacosx-version-min=11.0' -o bin/arm64 .
    v "${flags[@]}" -arch amd64 -cflags '-Os -arch x86_64 -mmacosx-version-min=11.0' -o bin/amd64 .
    strip bin/arm64 bin/amd64
    lipo -create bin/arm64 bin/amd64 -output bin/app-installer
    codesign --force --sign - bin/app-installer
    cp bin/app-installer dist/app-installer-darwin-universal # what self-update fetches
    app="bin/App Installer.app"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS"
    cp bin/app-installer "$app/Contents/MacOS/app-installer"
    cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>App Installer</string>
  <key>CFBundleIdentifier</key><string>com.tigawanna.app-installer</string>
  <key>CFBundleExecutable</key><string>app-installer</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
    codesign --force --sign - "$app"
    ditto -c -k --keepParent "$app" dist/app-installer-darwin-universal.zip # the first download
    ;;
  *)
    # Direct3D works on every Windows PC. OpenGL, V's default, needs a graphics
    # driver, so the window would crash on virtual machines and fresh installs.
    flags+=(-d sokol_d3d11)
    v "${flags[@]}" -cflags '-Os -static' -subsystem windows -o dist/app-installer-windows-amd64.exe .
    v "${flags[@]}" -cflags '-Os -static' -subsystem console -o bin/app-installer.exe .
    strip dist/app-installer-windows-amd64.exe
    rm -f dist/*.manifest # V's long-path setting, which only works beside the program
    ;;
esac
ls -l dist
