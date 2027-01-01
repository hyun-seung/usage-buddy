#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build/module-cache
xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift -parse-as-library Tests/ClaudeBridgeMain.swift -o .build/claude-tests
.build/claude-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Tests/main.swift -o .build/model-tests
.build/model-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Tests/ProtocolMain.swift -o .build/protocol-tests
.build/protocol-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Tests/CredentialRotationMain.swift -o .build/rotation-tests
.build/rotation-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/LoginLaunch.swift Tests/LoginLaunchMain.swift -o .build/login-launch-tests
.build/login-launch-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/UsageNotifications.swift Tests/UsageNotificationsMain.swift -o .build/notification-tests
.build/notification-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Tests/ConnectionDiagnosticsMain.swift -o .build/diagnostic-tests
.build/diagnostic-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/UsageNotifications.swift Tests/ResetNotificationsMain.swift -o .build/reset-notification-tests
.build/reset-notification-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/UsageNotifications.swift Tests/NotificationSelectionsMain.swift -o .build/notification-selection-tests
.build/notification-selection-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/AccountLogin.swift Tests/AccountOnboardingMain.swift -o .build/account-onboarding-tests
.build/account-onboarding-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Tests/RefreshFeedbackMain.swift -o .build/refresh-feedback-tests
.build/refresh-feedback-tests
xcrun swiftc -swift-version 6 -warnings-as-errors -parse-as-library -module-cache-path .build/module-cache \
 Sources/UsageBuddy/Profiles.swift Sources/UsageBuddy/ClaudeBridge.swift Sources/UsageBuddy/BuddyIcon.swift Sources/UsageBuddy/Model.swift Sources/UsageBuddy/CodexClient.swift Sources/UsageBuddy/AccountAppearance.swift Sources/UsageBuddy/MenuBarTitle.swift Tests/MenuBarTitleMain.swift -o .build/menu-bar-title-tests
.build/menu-bar-title-tests
sh scripts/test-refresh-stability.sh --notifications
