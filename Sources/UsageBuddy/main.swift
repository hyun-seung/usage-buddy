import AppKit
import SwiftUI
import Combine
import Darwin

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    let popover = NSPopover()
    var store: UsageStore!
    var loginLaunch: LoginLaunchController!
    var usageNotifications: UsageNotificationController!
    var accountLogin: AccountLoginController!
    var activationObserver: NSObjectProtocol?
    var settingsWindow: NSWindow?
    var menuPreviewWindow: NSWindow?
    var accountsWindow: NSWindow?
    var diagnosticsWindow: NSWindow?
    var observer: AnyCancellable?
    var workspaceObservers: [NSObjectProtocol] = []
    var smokeTimer: Timer?
    var previewTimer: Timer?
    var freshnessTimer: Timer?
    var smokeFailed = false
    var smokeOpened = false
    private var testSuite: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Explicit one-shot maintenance commands use this application's real bundle identity.
        // Normal launch, smoke and preview never opt into registration.
        let arguments = CommandLine.arguments
        if arguments.contains("--enable-login-launch") || arguments.contains("--disable-login-launch") || arguments.contains("--login-launch-status") {
            guard !arguments.contains("--smoke"), !arguments.contains("--preview") else { exit(2) }
            guard !(arguments.contains("--enable-login-launch") && arguments.contains("--disable-login-launch")) else { exit(2) }
            let service = SystemLoginLaunchService()
            if arguments.contains("--disable-login-launch") {
                if service.state.registered {
                    do { try service.unregister() }
                    catch { print("login-launch-unregister-error-code=\((error as NSError).code)") }
                }
                if service.state == .off { print("login-launch-status=not-registered"); exit(0) }
                print("login-launch-disable=unverified")
                exit(2)
            }
            if arguments.contains("--enable-login-launch"), !service.state.registered {
                do { try service.register() }
                catch {
                    let native = error as NSError
                    print("login-launch-register-error-code=\(native.code)")
                }
            }
            switch service.state {
            case .enabled: print("login-launch-status=enabled"); exit(0)
            case .requiresApproval: print("login-launch-status=requires-approval"); exit(2)
            case .off: print("login-launch-status=not-registered"); exit(2)
            case .notFound: print("login-launch-status=not-found"); exit(2)
            case .unavailable: print("login-launch-status=unavailable"); exit(2)
            }
        }
        let isSmoke = CommandLine.arguments.contains("--smoke")
        let isPreview = CommandLine.arguments.contains("--preview")
        let defaults: UserDefaults
        if isSmoke || isPreview {
            let suite = "dev.usagebuddy.smoke.\(UUID().uuidString)"
            testSuite = suite
            defaults = UserDefaults(suiteName: suite)!
        } else {
            defaults = .standard
        }
        loginLaunch = LoginLaunchController(service: isSmoke || isPreview ? nil : SystemLoginLaunchService())
        usageNotifications = UsageNotificationController(defaults: defaults, service: isSmoke || isPreview ? nil : SystemUsageNotificationService())
        Task { await usageNotifications.refresh() }
        activationObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.loginLaunch.refresh()
                Task { await self?.usageNotifications.refresh() }
            }
        }
        let configuration: CodexConfiguration? = isSmoke || isPreview ? nil : .discover()
        store = UsageStore(defaults: defaults, configuration: configuration)
        accountLogin = AccountLoginController(configuration: configuration)
        store.onFreshSnapshot = { [weak self] account, fetchedAt in
            guard let self else { return }
            let alias = store.name(for: account)
            let name = (alias.contains("@") ? "Codex 계정" : alias) + " (" + store.color(for: account.id).title + ")"
            let allowedLimits = store.preferences.notificationLimitSelections[account.id]
            Task { await self.usageNotifications.receive(account, displayName: name, fetchedAt: fetchedAt, allowedLimits: allowedLimits) }
        }
        let view = MenuView(store: store, settings: { [weak self] in self?.showSettings() },
                            about: { [weak self] in self?.showAbout() },
                            quit: { NSApp.terminate(nil) },
                            manageAccounts: { [weak self] in self?.showAccounts() },
                            diagnoseConnections: { [weak self] in self?.showDiagnostics() })
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: 340, height: 250)
        popover.behavior = isPreview ? .applicationDefined : .transient
        popover.animates = false
        observer = store.objectWillChange.sink { [weak self] _ in
            // @Published sends before the stored value changes; update on the next main run-loop turn.
            Task { @MainActor [weak self] in self?.updateStatus() }
        }
        updateStatus()
        if !isSmoke && !isPreview {
            let center = NSWorkspace.shared.notificationCenter
            workspaceObservers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.store.pause() }
            })
            workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.store.resume() }
            })
            store.start()
            freshnessTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateStatus() }
            }
        }
        if isPreview {
            previewTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    if arguments.contains("--preview-menu-window"), let self {
                        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
                        window.title = "UsageBuddy 샘플 메뉴"
                        window.styleMask = [.titled, .closable]
                        window.isReleasedWhenClosed = false
                        window.center()
                        self.menuPreviewWindow = window
                        window.orderFront(nil)
                        print("menu-preview-window=\(window.windowNumber)")
                    } else if arguments.contains("--preview-accounts") {
                        self?.showAccounts()
                        print("accounts-preview-window=\(self?.accountsWindow?.windowNumber ?? 0)")
                    } else if arguments.contains("--preview-diagnostics") {
                        self?.showDiagnostics()
                        print("diagnostics-preview-window=\(self?.diagnosticsWindow?.windowNumber ?? 0)")
                    } else if let index = arguments.firstIndex(of: "--settings-tab"),
                       arguments.indices.contains(index + 1), let section = SettingsSection(rawValue: arguments[index + 1]) {
                        self?.showSettings(section: section)
                        print("settings-preview-window=\(self?.settingsWindow?.windowNumber ?? 0)")
                    } else { self?.togglePopover() }
                    print("preview-shown=\(self?.popover.isShown == true) window=\(self?.popover.contentViewController?.view.window?.windowNumber ?? 0) size=\(self?.popover.contentSize ?? .zero)")
                }
            }
        }
        if isSmoke {
            smokeTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.statusItem.button?.performClick(nil)
                    self.smokeOpened = self.popover.isShown
                    if let button = self.statusItem.button {
                        print("anchor-visible=\(button.window?.isVisible == true) bounds=\(button.bounds) popover=\(self.popover.isShown)")
                    }
                    self.runSmoke()
                }
            }
        }
    }

    func updateStatus() {
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            statusItem.button?.target = self
            statusItem.button?.action = #selector(togglePopover(_:))
        }
        guard let button = statusItem.button else { return }
        let summaries = store.menuBarSummaries
        let title = NSMutableAttributedString()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]
        for (index, summary) in summaries.enumerated() {
            if index > 0 { title.append(NSAttributedString(string: "  ·  ", attributes: attributes)) }
            let attachment = NSTextAttachment()
            attachment.image = summary.color.symbolImage(summary.symbol)
            attachment.bounds = NSRect(x: 0, y: -2, width: 13, height: 13)
            title.append(NSAttributedString(attachment: attachment))
            let label = store.preferences.showMenuBarNames ? " \(summary.name) \(summary.valueText)" : " \(summary.valueText)"
            title.append(NSAttributedString(string: label, attributes: attributes))
            if summary.warning != nil {
                let warning = NSTextAttachment()
                warning.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(hierarchicalColor: .labelColor))
                warning.bounds = NSRect(x: 0, y: -1, width: 10, height: 10)
                title.append(NSAttributedString(string: " ", attributes: attributes))
                title.append(NSAttributedString(attachment: warning))
            }
        }
        if summaries.isEmpty {
            let attachment = NSTextAttachment()
            attachment.image = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: nil)
            attachment.bounds = NSRect(x: 0, y: -2, width: 14, height: 14)
            title.append(NSAttributedString(attachment: attachment))
        }
        if store.isDemo { title.append(NSAttributedString(string: " · 예시", attributes: attributes)) }
        button.image = nil
        button.attributedTitle = title
        let details = summaries.map { summary in
            let account = store.accounts.first(where: { $0.id == summary.id })
            var name = account.map { store.name(for: $0) } ?? summary.name
            if let email = account?.email, name != email { name += " <\(email)>" }
            let plan = !store.isDemo ? " · \(account?.planTitle ?? "플랜 미확인")" : ""
            let health = summary.warning.map { " · ⚠ " + $0 } ?? ""
            return "\(name)\(plan) · \(summary.color.title) · \(summary.limitLabel) · \(store.preferences.mode.shortTitle) \(summary.valueText)\(health)"
        }.joined(separator: "\n")
        let identification = summaries.isEmpty ? "메뉴바 표시 계정 없음 · 클릭해 설정에서 다시 표시" : details
        button.toolTip = "UsageBuddy\n\(identification)\n\(store.statusMessage)"
        button.setAccessibilityLabel("UsageBuddy, \(identification)")
    }
    @objc func togglePopover(_ sender: NSStatusBarButton? = nil) {
        guard let button = sender ?? statusItem?.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
    func showSettings(section: SettingsSection = .general) {
        popover.performClose(nil)
        loginLaunch.refresh()
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(store: store, loginLaunch: loginLaunch, usageNotifications: usageNotifications, manageAccounts: { [weak self] in self?.showAccounts() }, diagnoseConnections: { [weak self] in self?.showDiagnostics() }, initialSection: section))
            let window = NSWindow(contentViewController: controller)
            window.title = "UsageBuddy 설정"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
    func showDiagnostics() {
        popover.performClose(nil)
        if diagnosticsWindow == nil {
            let controller = NSHostingController(rootView: ConnectionDiagnosticsView(store: store, manageAccounts: { [weak self] in self?.showAccounts() }))
            let window = NSWindow(contentViewController: controller)
            window.title = "UsageBuddy 연결 상태 진단"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            diagnosticsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        diagnosticsWindow?.makeKeyAndOrderFront(nil)
    }
    func showAccounts() {
        popover.performClose(nil)
        store.refreshCandidates()
        if accountsWindow == nil {
            let controller = NSHostingController(rootView: AccountManagerView(store: store, login: accountLogin))
            let window = NSWindow(contentViewController: controller)
            window.title = "UsageBuddy 계정 관리"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            accountsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        accountsWindow?.makeKeyAndOrderFront(nil)
    }
    func showAbout() {
        popover.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "UsageBuddy",
            .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "개발 빌드",
            .version: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            .credits: NSAttributedString(string: "Codex 구독 한도를 위한 macOS 메뉴바 앱\n공식 Codex CLI로 조회합니다.")
        ])
    }
    private func check(_ condition: Bool, _ label: String) {
        print("\(label)=\(condition ? "PASS" : "FAIL")")
        if !condition { smokeFailed = true }
    }
    func runSmoke() {
        guard let testSuite, let defaults = UserDefaults(suiteName: testSuite) else {
            smokeFailed = true
            NSApp.terminate(nil)
            return
        }
        check(statusItem.button?.window != nil, "status-item-window")
        check(!loginLaunch.canChange && !loginLaunch.isEnabled, "sample-does-not-register-login-item")
        let systemLoginState = SystemLoginLaunchService().state
        let readOnlyLogin = LoginLaunchController(service: SystemLoginLaunchService())
        check(readOnlyLogin.state == systemLoginState && SystemLoginLaunchService().state == systemLoginState, "native-login-status-read-only")
        check(AccountIcon.allCases.allSatisfy {
            NSImage(systemSymbolName: $0.rawValue, accessibilityDescription: nil) != nil
        }, "system-icon-availability")
        check(smokeOpened, "popover-opened")
        store.setMode(.used)
        updateStatus()
        check(statusItem.button?.title.contains("32%") == true, "used-summary")
        store.select("demo-work")
        check(store.rename("demo-work", to: "디자인 작업"), "rename")
        check(store.setIcon(.star, for: "demo-work"), "icon-selection")
        check(store.setColor(.orange, for: "demo-work"), "account-color-selection")
        updateStatus()
        check(statusItem.button?.title.contains("76%") == true, "second-account-summary")
        check(store.menuBarSummaries.count == 2 && statusItem.button?.title.contains("32%") == true, "all-account-values")
        store.setMenuBarMode(.selected)
        updateStatus()
        check(store.menuBarSummaries.count == 1 && statusItem.button?.title.contains("76%") == true && statusItem.button?.title.contains("32%") == false, "selected-only-mode")
        store.setMenuBarMode(.all)
        updateStatus()
        check(statusItem.button?.title.contains("32%") == true && statusItem.button?.title.contains("76%") == true, "restore-all-values")
        check(store.selectLimit("weekly", for: "demo-work"), "select-weekly-window")
        updateStatus()
        check(statusItem.button?.title.contains("44%") == true && statusItem.button?.toolTip?.contains("7일") == true, "weekly-summary-and-tooltip")
        let windowRestored = UsageStore(defaults: defaults)
        check(windowRestored.menuBarLimit(for: windowRestored.accounts[1])?.id == "weekly", "window-selection-reload")
        check(store.selectLimit(nil, for: "demo-work"), "automatic-window-restore")
        updateStatus()
        store.setShowMenuBarNames(false)
        updateStatus()
        check(store.menuBarSummaries.allSatisfy { statusItem.button?.title.contains($0.name) == false }, "menu-names-hidden")
        check(statusItem.button?.title.contains("32%") == true && statusItem.button?.title.contains("76%") == true, "hidden-names-keep-values")
        check(statusItem.button?.toolTip?.contains("디자인 작업") == true, "hidden-names-keep-identification")
        let restored = UsageStore(defaults: defaults)
        check(restored.preferences.mode == .used && restored.name(for: restored.selectedAccount) == "디자인 작업", "preferences-reload")
        check(restored.icon(for: restored.selectedAccount) == "star", "icon-reload")
        check(restored.color(for: "demo-work") == .orange, "account-color-reload")
        check(store.menuBarSummaries[0].color != store.menuBarSummaries[1].color, "account-colors-distinct")
        check(AccountColor.blue.symbolImage("person")?.isTemplate == false, "colored-symbol-not-template")
        check(hasColor(AccountColor.blue.symbolImage("person")), "symbol-colored-pixels")
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                check(hasColor(AccountColor.purple.symbolImage("star")), "colored-symbol-\(name.rawValue)")
            }
        }
        check(!restored.preferences.showMenuBarNames, "name-visibility-reload")
        store.setShowMenuBarNames(true)
        updateStatus()
        check(store.menuBarSummaries.allSatisfy { statusItem.button?.title.contains($0.name) == true }, "menu-names-restored")
        store.moveAccount("demo-work", by: -1)
        updateStatus()
        check(store.menuBarSummaries.map(\.id) == ["demo-work", "demo-personal"], "reordered-summaries")
        store.setMenuBarVisible(false, for: "demo-personal")
        updateStatus()
        check(statusItem.button?.title.contains("32%") == false && statusItem.button?.title.contains("76%") == true, "individual-account-hidden")
        store.setMenuBarVisible(false, for: "demo-work")
        updateStatus()
        check(store.menuBarSummaries.isEmpty && (statusItem.button?.attributedTitle.length ?? 0) > 0, "all-hidden-recovery-icon")
        let layoutRestored = UsageStore(defaults: defaults)
        check(layoutRestored.menuBarSummaries.isEmpty && layoutRestored.orderedAccounts.first?.id == "demo-work", "layout-settings-reload")
        popover.performClose(nil)
        check(!popover.isShown, "popover-close")
        finishSmoke()
    }
    private func finishSmoke() {
        statusItem.button?.performClick(nil)
        check(popover.isShown, "status-button-reopen")
        popover.performClose(nil)
        print("ui-smoke=\(smokeFailed ? "FAIL" : "PASS")")
        if smokeFailed {
            applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            exit(EXIT_FAILURE)
        }
        NSApp.terminate(nil)
    }
    private func hasColor(_ image: NSImage?) -> Bool {
        guard let image,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        for y in 0..<32 {
            for x in 0..<32 {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.1 else { continue }
                let components = [color.redComponent, color.greenComponent, color.blueComponent]
                if (components.max() ?? 0) - (components.min() ?? 0) > 0.1 { return true }
            }
        }
        return false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        store?.pause()
        Task { @MainActor [weak self] in
            await self?.accountLogin?.shutdown()
            await self?.store?.shutdown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        smokeTimer?.invalidate()
        previewTimer?.invalidate()
        freshnessTimer?.invalidate()
        observer?.cancel()
        if let activationObserver { NotificationCenter.default.removeObserver(activationObserver) }
        activationObserver = nil
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        accountLogin?.cancel()
        store?.stop()
        popover.performClose(nil)
        menuPreviewWindow?.close()
        settingsWindow?.close()
        accountsWindow?.close()
        diagnosticsWindow?.close()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
        if let testSuite { UserDefaults.standard.removePersistentDomain(forName: testSuite) }
        print("UsageBuddy-cleanup=complete")
    }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
if delegate.smokeFailed { exit(EXIT_FAILURE) }
