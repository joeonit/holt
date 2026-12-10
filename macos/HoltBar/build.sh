#!/bin/bash
# Build HoltBar.app (the holt menu-bar app) with the Swift compiler that comes with Xcode or the
# Command Line Tools. No Xcode project, no dependencies.
#
#   macos/HoltBar/build.sh              build into macos/HoltBar/build/HoltBar.app
#   macos/HoltBar/build.sh --install    also copy it to ~/Applications and open it
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out="$here/build/HoltBar.app"
version=$(awk -F'"?=' '/^HOLT_VERSION=/ { gsub(/"/, "", $2); print $2 }' "$repo/lib/holt/core.sh")

rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
arch=$(uname -m)
xcrun swiftc -O -swift-version 5 -parse-as-library -target "$arch-apple-macos13.0" \
  -o "$out/Contents/MacOS/HoltBar" "$here/HoltBar.swift"

cat >"$out/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>HoltBar</string>
  <key>CFBundleDisplayName</key><string>HoltBar</string>
  <key>CFBundleIdentifier</key><string>dev.holt.holtbar</string>
  <key>CFBundleExecutable</key><string>HoltBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${version}</string>
  <key>CFBundleVersion</key><string>${version}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>HoltBar opens holt commands in Terminal when you click a task.</string>
  <key>HoltPath</key><string>${repo}/bin/holt</string>
</dict>
</plist>
EOF
codesign --force --sign - "$out" >/dev/null 2>&1 || echo "note: ad-hoc signing failed; the app still runs locally"
echo "built $out"

if [ "${1:-}" = --install ]; then
  mkdir -p "$HOME/Applications"
  pkill -x HoltBar 2>/dev/null || true
  rm -rf "$HOME/Applications/HoltBar.app"
  cp -R "$out" "$HOME/Applications/"
  open "$HOME/Applications/HoltBar.app"
  echo "installed ~/Applications/HoltBar.app and opened it (look in the menu bar)"
fi
