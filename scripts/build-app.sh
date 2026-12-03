#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app_dir="$PWD/.build/UsageBuddy.app"
mkdir -p "$app_dir/Contents/MacOS" "$PWD/.build/module-cache"
xcrun swiftc -swift-version 6 -warnings-as-errors \
  -module-cache-path "$PWD/.build/module-cache" \
  Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/LoginLaunch.swift Sources/UsageBuddy/UsageNotifications.swift Sources/UsageBuddy/AccountAppearance.swift Sources/UsageBuddy/MenuView.swift Sources/UsageBuddy/AccountManagerView.swift Sources/UsageBuddy/ConnectionDiagnosticsView.swift Sources/UsageBuddy/main.swift \
  -o "$app_dir/Contents/MacOS/UsageBuddy"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.usagebuddy.app</string>
<key>CFBundleName</key><string>UsageBuddy</string>
<key>CFBundleDisplayName</key><string>UsageBuddy</string>
<key>CFBundleExecutable</key><string>UsageBuddy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
