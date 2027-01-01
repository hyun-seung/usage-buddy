#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
app_dir="$PWD/.build/UsageBuddy.app"
app_version="$(cat VERSION)"
app_build="$(cat BUILD_NUMBER)"
if ! printf '%s\n' "$app_version" | /usr/bin/grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  printf '%s\n' 'Invalid VERSION: expected X.Y.Z' >&2
  exit 1
fi
case "$app_build" in ''|*[!0-9]*) printf '%s\n' 'Invalid BUILD_NUMBER: expected a positive integer' >&2; exit 1;; esac
if [ "$app_build" -lt 1 ]; then
  printf '%s\n' 'Invalid BUILD_NUMBER: expected a positive integer' >&2
  exit 1
fi
mkdir -p "$app_dir/Contents/MacOS" "$PWD/.build/module-cache"
xcrun swiftc -swift-version 6 -warnings-as-errors \
  -module-cache-path "$PWD/.build/module-cache" \
  Sources/UsageBuddy/WorkspaceSleepObserver.swift Sources/UsageBuddy/SummaryShortcut.swift \
  Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/LoginLaunch.swift Sources/UsageBuddy/UsageNotifications.swift Sources/UsageBuddy/AccountAppearance.swift Sources/UsageBuddy/MenuBarTitle.swift Sources/UsageBuddy/MenuView.swift Sources/UsageBuddy/AccountManagerView.swift Sources/UsageBuddy/AccountLogin.swift Sources/UsageBuddy/ConnectionDiagnosticsView.swift Sources/UsageBuddy/main.swift \
  -o "$app_dir/Contents/MacOS/UsageBuddy"
xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path "$PWD/.build/module-cache" \
  Sources/UsageBuddy/ClaudeBridge.swift Sources/ClaudeStatus/main.swift -o "$app_dir/Contents/MacOS/UsageBuddyClaude"
codesign --force --sign - "$app_dir/Contents/MacOS/UsageBuddyClaude"
cat > "$app_dir/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.usagebuddy.app</string>
<key>CFBundleName</key><string>UsageBuddy</string>
<key>CFBundleDisplayName</key><string>UsageBuddy</string>
<key>CFBundleExecutable</key><string>UsageBuddy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$app_version</string>
<key>CFBundleVersion</key><string>$app_build</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
