#!/bin/sh
# Explicit GUI session check. Never invoked by test.sh or CI.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  --status|--request|--deliver) ;;
  *) echo 'Use --status, --request or --deliver' >&2; exit 2 ;;
esac
[ "$#" -eq 1 ] || exit 2
app="$PWD/.build/notification-check/UsageBuddy.app"
if [ ! -f .build/UsageBuddy.app/Contents/Info.plist ]; then
  sh scripts/build-app.sh
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/module-cache
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp .build/UsageBuddy.app/Contents/Info.plist "$app/Contents/Info.plist"
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
  Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift \
  Sources/UsageBuddy/UsageNotifications.swift Tests/NotificationDeliveryMain.swift -o "$app/Contents/MacOS/UsageBuddy"
codesign --force --sign - "$app"
exec "$app/Contents/MacOS/UsageBuddy" "$1"
