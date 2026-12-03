import AppKit

// Isolated AppKit experiment. No accounts, network, settings persistence or CLI child processes.
@MainActor
final class ProbePanel: NSPanel {
    var positionLocked = false
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DragHeader: NSTextField {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let panel = window as? ProbePanel, !panel.positionLocked else { return }
        panel.performDrag(with: event)
    }
}

@MainActor
final class Probe: NSObject, NSApplicationDelegate {
    let panel = ProbePanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 260),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var item: NSStatusItem!
    var timer: Timer?
    var restoreTimer: Timer?
    var smokeTimer: Timer?
    var ticks = 0
    var modern = false
    var highLevel = false
    let status = NSTextField(wrappingLabelWithString: "")
    let lockItem = NSMenuItem(title: "Lock position", action: #selector(toggleLock), keyEquivalent: "")
    let throughItem = NSMenuItem(title: "Click through", action: #selector(toggleThrough), keyEquivalent: "")
    let presetItem = NSMenuItem(title: "Use all-applications preset", action: #selector(togglePreset), keyEquivalent: "")
    let levelItem = NSMenuItem(title: "Use status-bar level", action: #selector(toggleLevel), keyEquivalent: "")
    var smokeStep = 0
    var smokePassed = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        panel.title = "UsageBuddy — NO AUTH / MOCK"
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .windowBackgroundColor
        panel.hasShadow = true
        panel.isMovable = true
        panel.isMovableByWindowBackground = false
        configure()

        let header = DragHeader(labelWithString: "UsageBuddy · NO AUTH / MOCK")
        header.font = .boldSystemFont(ofSize: 15)
        header.toolTip = "Drag this heading; lock from menu to disable."
        let subtitle = NSTextField(labelWithString: "Synthetic display only · no usage data")
        subtitle.font = .systemFont(ofSize: 11)
        status.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        let stack = NSStackView(views: [header, subtitle, status,
            button("Hide for 3 seconds", #selector(hideBriefly)),
            button("Toggle position lock", #selector(toggleLock)),
            button("Enable click through (recover: UB0 menu)", #selector(toggleThrough))])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        panel.contentView = content
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -18)
        ])
        if let screen = NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - 380, y: screen.visibleFrame.maxY - 300))
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "UB0"
        let menu = NSMenu()
        for (title, action) in [("Show HUD", #selector(show)), ("Hide HUD", #selector(hide))] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        for entry in [lockItem, throughItem, presetItem, levelItem] {
            entry.target = self
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit overlay experiment", action: #selector(quitProbe), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        show()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.ticks += 1
                self.updateStatus()
                // Safety stop: a forgotten experiment never stays around indefinitely.
                if self.ticks >= 900 { self.quitProbe() }
            }
        }
        if CommandLine.arguments.contains("--smoke") {
            smokeTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.smoke() }
            }
        }
    }

    func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    func configure() {
        panel.collectionBehavior = modern
            ? [.canJoinAllSpaces, .canJoinAllApplications, .ignoresCycle]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.level = highLevel ? .statusBar : .floating
        presetItem.state = modern ? .on : .off
        levelItem.state = highLevel ? .on : .off
    }

    func updateStatus() {
        status.stringValue = "Preset: \(modern ? "all-applications" : "fullScreenAuxiliary")\n"
            + "Level: \(highLevel ? "statusBar" : "floating") · key: \(panel.isKeyWindow)\n"
            + "Lock: \(panel.positionLocked) · through: \(panel.ignoresMouseEvents)\n"
            + "Active Space: \(panel.isOnActiveSpace) · \(ticks)s / 900s"
    }

    @objc func show() { panel.orderFrontRegardless(); updateStatus() }
    @objc func hide() { panel.orderOut(nil) }
    @objc func hideBriefly() {
        hide()
        restoreTimer?.invalidate()
        restoreTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.show() }
        }
    }
    @objc func toggleLock() {
        panel.positionLocked.toggle()
        lockItem.state = panel.positionLocked ? .on : .off
        updateStatus()
    }
    @objc func toggleThrough() {
        panel.ignoresMouseEvents.toggle()
        throughItem.state = panel.ignoresMouseEvents ? .on : .off
        updateStatus()
    }
    @objc func togglePreset() { modern.toggle(); configure(); updateStatus() }
    @objc func toggleLevel() { highLevel.toggle(); configure(); updateStatus() }
    @objc func quitProbe() { NSApp.terminate(nil) }

    // Real AppKit state checks, not a substitute for keyboard, pointer or full-screen observation.
    func smoke() {
        let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var result = false
        var name = ""
        switch smokeStep {
        case 0: hide(); name = "hide"; result = !panel.isVisible
        case 1: show(); name = "show"; result = panel.isVisible && !panel.isKeyWindow && !panel.isMainWindow
        case 2: toggleThrough(); name = "through-on"; result = panel.ignoresMouseEvents
        case 3: toggleThrough(); name = "through-off"; result = !panel.ignoresMouseEvents
        case 4: toggleLock(); name = "lock-on"; result = panel.positionLocked
        case 5: toggleLock(); name = "lock-off"; result = !panel.positionLocked
        case 6: togglePreset(); name = "modern-preset"; result = panel.collectionBehavior.contains(.canJoinAllApplications)
        case 7: togglePreset(); name = "classic-preset"; result = panel.collectionBehavior.contains(.fullScreenAuxiliary)
        default:
            print("smoke-result=\(smokePassed ? "PASS" : "FAIL")")
            quitProbe()
            return
        }
        let unchanged = before != nil && before == NSWorkspace.shared.frontmostApplication?.processIdentifier
        smokePassed = smokePassed && result && unchanged
        print("\(name): state=\(result) frontmostUnchanged=\(unchanged)")
        smokeStep += 1
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        restoreTimer?.invalidate()
        smokeTimer?.invalidate()
        panel.orderOut(nil)
        if let item { NSStatusBar.system.removeStatusItem(item) }
        print("probe-cleanup=complete")
    }
}

let app = NSApplication.shared
let delegate = Probe()
app.delegate = delegate
app.run()
