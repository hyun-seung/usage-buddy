import AppKit

@MainActor
final class WorkspaceSleepObserver {
    private let center: NotificationCenter
    private var tokens: [NSObjectProtocol] = []

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter,
         willSleep: @escaping @MainActor @Sendable () -> Void,
         didWake: @escaping @MainActor @Sendable () -> Void) {
        self.center = center
        tokens.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { willSleep() }
        })
        tokens.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { didWake() }
        })
    }

    func stop() {
        for token in tokens { center.removeObserver(token) }
        tokens.removeAll()
    }
}
