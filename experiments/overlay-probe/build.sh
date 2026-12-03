#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
app_dir="$PWD/.build/UsageBuddyOverlayProbe.app"
mkdir -p "$app_dir/Contents/MacOS" "$PWD/.build/module-cache"
xcrun swiftc -swift-version 6 -warnings-as-errors \
  -module-cache-path "$PWD/.build/module-cache" \
  experiments/overlay-probe/main.swift \
  -o "$app_dir/Contents/MacOS/UsageBuddyOverlayProbe"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.usagebuddy.overlay-probe</string>
<key>CFBundleName</key><string>UsageBuddy Overlay Probe</string>
<key>CFBundleExecutable</key><string>UsageBuddyOverlayProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
