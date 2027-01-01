import Foundation

@MainActor
final class FakeUsageNotificationService: UsageNotificationService {
    var state: UsageNotificationPermission = .unknown
    var requests = 0
    var sends: [(String, String, String)] = []
    var failSend = false
    func permission() async -> UsageNotificationPermission { state }
    func requestPermission() async throws { requests += 1; state = .allowed }
    func send(id: String, title: String, body: String) async throws {
        if failSend { throw CocoaError(.featureUnsupported) }
        await Task.yield()
        sends.append((id, title, body))
    }
}

@main
struct UsageNotificationTests {
    @MainActor
    static func main() async {
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let suite = "dev.usagebuddy.notifications-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        func limit(_ id: String = "weekly", used: Double? = 80, reset: Date? = nil, duration: Int = 10080) -> UsageLimit {
            UsageLimit(id: id, label: "7일", usedPercent: used, resetsAt: reset, windowDurationMins: duration)
        }
        func account(_ id: String = "codex:fixture", limits: [UsageLimit]) -> UsageAccount {
            UsageAccount(id: id, defaultName: "fixture@example.test", symbol: "person", limits: limits)
        }
        let low = limit(reset: now.addingTimeInterval(3600))
        let a = account(limits: [low])
        let service = FakeUsageNotificationService()
        let controller = UsageNotificationController(defaults: defaults, service: service)
        await controller.refresh()
        expect(!controller.enabled && controller.threshold == 20 && service.requests == 0, "default off and startup never prompts")
        await controller.receive(a, displayName: a.defaultName, fetchedAt: now, now: now)
        expect(service.sends.isEmpty, "disabled never sends")
        await controller.setEnabled(true)
        expect(controller.enabled && service.requests == 1 && controller.canTest, "enable requests permission once")
        async let first: Void = controller.receive(a, displayName: a.defaultName, fetchedAt: now, now: now)
        async let second: Void = controller.receive(a, displayName: a.defaultName, fetchedAt: now, now: now)
        _ = await (first, second)
        expect(service.sends.count == 1, "concurrent snapshots deduplicated at inclusive threshold")
        expect(!service.sends[0].2.contains("@") && service.sends[0].2.contains("20%"), "notification omits default email")
        expect(!service.sends[0].0.contains("fixture"), "request identifier opaque")
        let restored = UsageNotificationController(defaults: defaults, service: service)
        await restored.receive(a, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 1 && restored.enabled, "dedup and enabled persist across restart")
        await controller.receive(account("codex:other", limits: [low]), displayName: "업무", fetchedAt: now, now: now)
        expect(service.sends.count == 2, "separate accounts independent")
        await controller.receive(account(limits: [limit("short", reset: low.resetsAt, duration: 300)]), displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 3, "separate windows independent")
        let drift = limit(reset: now.addingTimeInterval(3605))
        let poll = now.addingTimeInterval(60)
        await controller.receive(account(limits: [drift]), displayName: "개인", fetchedAt: poll, now: poll)
        expect(service.sends.count == 3, "a corrected reset estimate is not a new cycle")
        let shiftedEarlier = limit(reset: now.addingTimeInterval(3595))
        await controller.receive(account(limits: [shiftedEarlier]), displayName: "개인", fetchedAt: poll, now: poll)
        expect(service.sends.count == 3, "earlier reset estimate cannot repeat alert")
        let next = limit(reset: now.addingTimeInterval(7200))
        let crossed = now.addingTimeInterval(3610)
        await controller.receive(account(limits: [next]), displayName: "개인", fetchedAt: crossed, now: crossed)
        expect(service.sends.count == 4, "new reset cycle can notify")
        for invalid in [limit(used: nil), limit(used: .nan), limit(used: -1), limit(used: 101), limit(reset: now.addingTimeInterval(-1))] {
            await controller.receive(account("codex:invalid", limits: [invalid]), displayName: "개인", fetchedAt: now, now: now)
        }
        await controller.receive(account("codex:old", limits: [low]), displayName: "개인", fetchedAt: now.addingTimeInterval(-180), now: now)
        await controller.receive(account("codex:future", limits: [low]), displayName: "개인", fetchedAt: now.addingTimeInterval(60), now: now)
        expect(service.sends.count == 4, "invalid, missing, expired, stale and future data never notify")
        let noReset = account("codex:no-reset", limits: [limit()])
        await controller.receive(noReset, displayName: "개인", fetchedAt: now, now: now)
        await controller.receive(noReset, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 5, "missing reset suppresses repeated polls")
        await controller.receive(account("codex:no-reset", limits: [limit(used: 50)]), displayName: "개인",
                                 fetchedAt: now.addingTimeInterval(-10), now: now)
        await controller.receive(noReset, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 5, "a delayed older recovery cannot rearm the current alert")
        await controller.receive(account("codex:no-reset", limits: [limit(used: 76)]), displayName: "개인", fetchedAt: now, now: now)
        await controller.receive(noReset, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 5, "small fluctuation does not rearm")
        await controller.receive(account("codex:no-reset", limits: [limit(used: 70)]), displayName: "개인", fetchedAt: now, now: now)
        await controller.receive(noReset, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 6, "observed recovery rearms missing-reset window")
        service.failSend = true
        let retry = account("codex:retry", limits: [low])
        await controller.receive(retry, displayName: "개인", fetchedAt: now, now: now)
        service.failSend = false
        await controller.receive(retry, displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 7, "failed delivery is not marked sent")
        service.state = .denied
        await controller.receive(account("codex:denied", limits: [low]), displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == 7 && !controller.canTest, "denied permission never sends or repeatedly prompts")
        await controller.setEnabled(false)
        await controller.setEnabled(true)
        expect(service.requests == 1, "denied toggle does not repeat authorization prompt")
        service.state = .allowed
        await controller.refresh()
        let beforeTest = service.sends.count
        await controller.test()
        expect(service.sends.count == beforeTest + 1 && service.sends.last?.0 == "usagebuddy-test", "explicit test uses separate identifier")
        controller.setThreshold(10)
        controller.setThreshold(99)
        expect(controller.threshold == 10 && UsageNotificationController(defaults: defaults, service: service).threshold == 10, "threshold validates and persists")
        await controller.receive(account("codex:ten", limits: [low]), displayName: "개인", fetchedAt: now, now: now)
        expect(service.sends.count == beforeTest + 1, "lower threshold respected")
        let tiny = limit(used: 99.6)
        let summary = MenuBarSummary(id: "tiny", name: "tiny", symbol: "person",
            percent: DisplayMode.remaining.percent(used: tiny.usedPercent), color: .blue, limitLabel: tiny.label, warning: nil)
        await controller.receive(account("codex:tiny", limits: [tiny]), displayName: "Fixture", fetchedAt: now, now: now)
        expect(summary.valueText == "<1%" && service.sends.last?.2.contains("잔여 " + summary.valueText) == true, "menu and alert agree below 1%")
        await controller.receive(account("codex:above", limits: [limit(used: 89.9)]), displayName: "Fixture", fetchedAt: now, now: now)
        expect(service.sends.count == beforeTest + 2, "display rounding never triggers a low alert early")
        let preview = UsageNotificationController(defaults: defaults, service: nil)
        await preview.setEnabled(true)
        await preview.test()
        expect(!preview.canChange && !preview.canTest, "preview never requests permission or sends")
        let ledger = String(data: defaults.data(forKey: "notifications.ledger.v1")!, encoding: .utf8)!
        expect(!ledger.contains("fixture") && !ledger.contains("@"), "persisted ledger contains no identity or email")
        var metadataPolicy = UsageNotificationPolicy()
        let metadataKey = UsageNotificationPolicy.key(accountID: a.id, limit: low)
        metadataPolicy.markSent(key: metadataKey, limit: low, now: now, threshold: 20)
        expect(metadataPolicy.candidate(accountID: a.id, limit: limit(), threshold: 20, fetchedAt: now, now: now) == nil, "reset metadata disappearing does not duplicate")
        metadataPolicy = UsageNotificationPolicy()
        metadataPolicy.markSent(key: metadataKey, limit: limit(), now: now, threshold: 20)
        expect(metadataPolicy.candidate(accountID: a.id, limit: low, threshold: 20, fetchedAt: now, now: now) == nil, "reset metadata appearing does not duplicate")
        let laterReset = limit(reset: now.addingTimeInterval(10080 * 60 + 60))
        expect(metadataPolicy.candidate(accountID: a.id, limit: laterReset, threshold: 20, fetchedAt: now, now: now) != nil, "known later cycle can rearm unknown-reset record")
        let stationary = account("codex:threshold", limits: [limit(used: 82)])
        let beforeChange = service.sends.count
        controller.setThreshold(20)
        await controller.receive(stationary, displayName: "Fixture", fetchedAt: now, now: now)
        expect(service.sends.count == beforeChange + 1, "initial threshold crossing at 18%")
        let reopened = UsageNotificationController(defaults: defaults, service: service)
        reopened.setThreshold(10)
        await reopened.receive(stationary, displayName: "Fixture", fetchedAt: poll, now: poll)
        reopened.setThreshold(20)
        let later = poll.addingTimeInterval(60)
        await reopened.receive(stationary, displayName: "Fixture", fetchedAt: later, now: later)
        expect(service.sends.count == beforeChange + 1, "threshold changes across restart cannot imply recovery")
        await reopened.receive(account(stationary.id, limits: [limit(used: 74)]), displayName: "Fixture", fetchedAt: later, now: later)
        await reopened.receive(stationary, displayName: "Fixture", fetchedAt: later, now: later)
        expect(service.sends.count == beforeChange + 2, "real recovery still rearms a window without a deadline")
        let oldRecord = try! JSONDecoder().decode(UsageNotificationRecord.self, from: Data(#"{"sentAt":0}"#.utf8))
        var legacy = UsageNotificationPolicy(records: [metadataKey: oldRecord])
        _ = legacy.candidate(accountID: a.id, limit: limit(used: 82), threshold: 10, fetchedAt: now, now: now)
        expect(legacy.candidate(accountID: a.id, limit: limit(used: 82), threshold: 20, fetchedAt: poll, now: poll) == nil,
               "legacy alert without stored threshold stays suppressed after lowering threshold")
        _ = legacy.candidate(accountID: a.id, limit: limit(used: 50), threshold: 20, fetchedAt: poll, now: poll)
        expect(legacy.candidate(accountID: a.id, limit: limit(used: 82), threshold: 20, fetchedAt: later, now: later) != nil,
               "legacy alert recovers after a sufficiently high balance")
        print("PASS: \(count) notification checks (fake service; no system permissions or banners changed)")
    }
}
