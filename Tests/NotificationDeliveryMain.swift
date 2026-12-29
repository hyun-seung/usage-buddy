import AppKit
import UserNotifications

// Count every request but forward at most one, even if deduplication regresses.
@MainActor
private final class CountingDelivery: UsageNotificationService {
    let system: SystemUsageNotificationService
    var attempts = 0
    var acceptedID: String?
    init(_ system: SystemUsageNotificationService) { self.system = system }
    func permission() async -> UsageNotificationPermission { await system.permission() }
    func requestPermission() async throws { throw CocoaError(.featureUnsupported) }
    func send(id: String, title: String, body: String) async throws {
        attempts += 1
        guard attempts == 1, id.hasPrefix("usagebuddy-group-"),
              body.contains("초기화"), body.contains("부족"), !body.contains("@") else {
            throw CocoaError(.featureUnsupported)
        }
        try await system.send(id: id, title: "테스트 · " + title, body: body)
        acceptedID = id
    }
}

// Manual, local-only check. Never starts a usage collector or accesses production defaults.
@main
@MainActor
final class NotificationDeliveryCheck: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = NotificationDeliveryCheck()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do { try await run(); exit(0) }
            catch { print("Notification check failed: code=\((error as NSError).code)"); exit(1) }
        }
    }

    func run() async throws {
        let args = CommandLine.arguments
        guard args.count == 2, ["--status", "--request", "--deliver"].contains(args[1]) else { exit(2) }
        let service = SystemUsageNotificationService()
        if args[1] == "--request", await service.permission() == .unknown {
            let timeout = Task {
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
                print("No response to the authorization request within two minutes")
                exit(2)
            }
            defer { timeout.cancel() }
            try await service.requestPermission()
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let permission = await service.permission()
        print("permission=\(permission) alerts=\(settings.alertSetting == .enabled) center=\(settings.notificationCenterSetting == .enabled) style=\(settings.alertStyle.rawValue)")
        guard args[1] == "--deliver" else { return }
        guard permission == .allowed else { exit(2) }
        try await checkDelivery(service)
    }

    func checkDelivery(_ service: SystemUsageNotificationService) async throws {
        let suite = "dev.usagebuddy.delivery-check." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "notifications.enabled")
        defaults.set(true, forKey: "notifications.resetEnabled")
        let delivery = CountingDelivery(service)
        let controller = UsageNotificationController(defaults: defaults, service: delivery)
        let now = Date()
        let before = now.addingTimeInterval(-30)
        let label = "가상 계정"
        func sample(_ baseline: Bool) -> UsageAccount {
            UsageAccount(id: suite, defaultName: label, symbol: "person", limits: [
                UsageLimit(id: "short", label: "5시간", usedPercent: baseline ? 70 : 10,
                           resetsAt: now.addingTimeInterval(baseline ? -10 : 17990), windowDurationMins: 300),
                UsageLimit(id: "week", label: "7일", usedPercent: baseline ? 60 : 95,
                           resetsAt: now.addingTimeInterval(86400), windowDurationMins: 10080)
            ])
        }
        await controller.receive(sample(true), displayName: label, fetchedAt: before, now: before)
        let current = sample(false)
        async let one: Void = controller.receive(current, displayName: label, fetchedAt: now, now: now)
        async let two: Void = controller.receive(current, displayName: label, fetchedAt: now, now: now)
        _ = await (one, two)
        await controller.receive(current, displayName: label, fetchedAt: now, now: now)
        let restored = UsageNotificationController(defaults: defaults, service: delivery)
        await restored.receive(current, displayName: label, fetchedAt: now, now: now)
        print("attempts=\(delivery.attempts) accepted=\(delivery.acceptedID != nil)")
        guard delivery.attempts == 1, let id = delivery.acceptedID else { throw CocoaError(.featureUnsupported) }
        let center = UNUserNotificationCenter.current()
        for _ in 0..<40 {
            let matches = await center.deliveredNotifications().filter { $0.request.identifier == id }
            if matches.count == 1 {
                print("PASS: matching notification in macOS Notification Center; visible banner not measured")
                return
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        print("Delivery unconfirmed: accepted but not found in Notification Center")
        throw CocoaError(.fileReadUnknown)
    }
}
