#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/module-cache
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift \
 Sources/UsageBuddy/WorkspaceSleepObserver.swift Tests/RefreshStabilityMain.swift -o .build/refresh-stability-tests
exec .build/refresh-stability-tests "$@"
