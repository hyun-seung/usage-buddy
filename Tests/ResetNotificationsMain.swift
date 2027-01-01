import Foundation

@MainActor
final class FakeResetNotificationService: UsageNotificationService {
    var state: UsageNotificationPermission = .unknown
    var requests = 0
    var sends: [(String, String)] = []
    var failSend = false
    func permission() async -> UsageNotificationPermission { state }
    func requestPermission() async throws { requests += 1; state = .allowed }
    func send(id: String, title: String, body: String) async throws {
        if failSend { throw CocoaError(.featureUnsupported) }
        await Task.yield()
        sends.append((id, body))
    }
}

@main
struct ResetNotificationTests {
    @MainActor
    static func main() async {
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let suite = "dev.usagebuddy.reset-test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        func limit(used: Double? = 90, end: TimeInterval? = 30, id: String = "custom", duration: Int? = 5) -> UsageLimit {
            UsageLimit(id: id, label: "5분", usedPercent: used, resetsAt: end.map { now.addingTimeInterval($0) }, windowDurationMins: duration)
        }
        func account(_ limits: [UsageLimit], id: String = "codex:fixture", plan: String? = "pro") -> UsageAccount {
            UsageAccount(id: id, defaultName: "fixture@example.test", symbol: "person", limits: limits, planType: plan)
        }
        let service = FakeResetNotificationService()
        let controller = UsageNotificationController(defaults: defaults, service: service)
        await controller.refresh()
        expect(!controller.resetEnabled && !controller.enabled && service.requests == 0, "new option defaults off and never prompts on launch")
        await controller.setResetEnabled(true)
        expect(controller.resetEnabled && !controller.enabled && controller.canTest && service.requests == 1, "reset-only enable requests permission once")
        await controller.receive(account([limit()]), displayName: "fixture@example.test", fetchedAt: now, now: now)
        expect(service.sends.isEmpty, "first snapshot only establishes baseline")
        let crossed = now.addingTimeInterval(31)
        await controller.receive(account([limit()]), displayName: "개인", fetchedAt: crossed, now: crossed)
        expect(service.sends.isEmpty, "deadline elapsed without new data never notifies")
        let recovered = account([limit(used: 12, end: 330)])
        async let first: Void = controller.receive(recovered, displayName: "fixture@example.test", fetchedAt: crossed, now: crossed)
        async let second: Void = controller.receive(recovered, displayName: "fixture@example.test", fetchedAt: crossed, now: crossed)
        _ = await (first, second)
        expect(service.sends.count == 1, "confirmed recovery concurrently notifies once")
        expect(service.sends[0].0.hasPrefix("usagebuddy-reset-") && !service.sends[0].0.contains("fixture"), "reset request has separate opaque identifier")
        expect(service.sends[0].1.contains("88%") && !service.sends[0].1.contains("@") && !service.sends[0].1.contains("100%"), "actual remaining value and no email or fabricated full quota")
        await controller.receive(recovered, displayName: "개인", fetchedAt: crossed.addingTimeInterval(1), now: crossed.addingTimeInterval(1))
        expect(service.sends.count == 1, "repeated polls never repeat reset")
        let restored = UsageNotificationController(defaults: defaults, service: service)
        await restored.receive(recovered, displayName: "개인", fetchedAt: crossed, now: crossed)
        expect(restored.resetEnabled && !restored.enabled && service.sends.count == 1, "restart keeps toggles and first snapshot has no retrospective alert")
        await restored.receive(account([limit(used: 80, end: 330)]), displayName: "개인", fetchedAt: crossed.addingTimeInterval(5), now: crossed.addingTimeInterval(5))
        await restored.receive(account([limit(used: 5, end: 630)]), displayName: "개인", fetchedAt: now.addingTimeInterval(331), now: now.addingTimeInterval(331))
        expect(service.sends.count == 2, "next cycle after restart can notify")
        let ledger = String(data: defaults.data(forKey: "notifications.resetLedger.v1")!, encoding: .utf8)!
        expect(!ledger.contains("fixture") && !ledger.contains("@") && !ledger.contains("usedPercent"), "persisted reset ledger contains hashes and times only")
        await restored.setResetEnabled(false)
        expect(!restored.resetEnabled && !restored.canTest && !restored.enabled, "both toggles can be independently off")
        await restored.setEnabled(true)
        expect(restored.enabled && !restored.resetEnabled && service.requests == 1, "low-only enable reuses authorization")
        let preview = UsageNotificationController(defaults: defaults, service: nil)
        await preview.setResetEnabled(true)
        expect(!preview.canChange && !preview.resetEnabled, "preview cannot enable reset notifications")

        var policy = UsageResetNotificationPolicy()
        let before = limit()
        let after = limit(used: 10, end: 330)
        func observe(_ value: UsageLimit, at: TimeInterval, accountID: String = "codex:a", plan: String? = "pro") -> String? {
            policy.observe(accountID: accountID, planType: plan, limit: value, fetchedAt: now.addingTimeInterval(at), now: now.addingTimeInterval(at))
        }
        expect(observe(before, at: 0) == nil, "policy first sample has no event")
        expect(observe(limit(used: 5, end: 330), at: 10) == nil, "reset estimate advancing before deadline is not reset evidence")
        policy.clearSession()
        _ = observe(before, at: 0)
        expect(observe(limit(used: 5, end: 30), at: 31) == nil, "past reset response is not confirmation")
        expect(observe(limit(used: 5, end: nil), at: 31) == nil, "missing reset never inferred from percentage")
        expect(observe(limit(used: 90, end: 330), at: 31) == nil, "new deadline without observed recovery does not notify")
        policy.clearSession()
        _ = observe(before, at: 0)
        expect(observe(after, at: 31, accountID: "codex:b") == nil, "identity change never mixes baselines")
        expect(observe(after, at: 31, plan: "plus") == nil, "subscription change reestablishes baseline")
        policy.clearSession()
        _ = observe(before, at: 0)
        expect(observe(limit(used: 10, end: 330, duration: 60), at: 31) == nil, "changed duration is a separate bucket")
        expect(observe(limit(used: 10, end: 330, id: "other"), at: 31) == nil, "separate limit has no inherited baseline")
        for invalid in [limit(used: nil, end: 330), limit(used: .nan, end: 330), limit(used: 101, end: 330)] {
            expect(observe(invalid, at: 31) == nil, "invalid percentage never confirms reset")
        }
        expect(policy.observe(accountID: "codex:a", planType: "pro", limit: after, fetchedAt: now.addingTimeInterval(31), now: now.addingTimeInterval(211)) == nil, "stale sample never confirms reset")
        let candidate = observe(after, at: 31)
        expect(candidate != nil, "missing or invalid observations did not corrupt good baseline")
        expect(observe(before, at: 0) == nil, "out-of-order observation ignored")
        expect(observe(after, at: 32) == candidate, "failed-delivery candidate available on next fresh poll")
        policy.markSent(key: candidate!, limit: after, now: crossed)
        expect(observe(after, at: 33) == nil, "acknowledged candidate removed and deduplicated")
        policy.clearSession()
        _ = observe(before, at: 0)
        expect(observe(after, at: 31) == nil, "reconstructed baseline still respects sent ledger")
        policy = UsageResetNotificationPolicy()
        _ = observe(limit(used: 0), at: 0)
        expect(observe(limit(used: 0, end: 330), at: 31) == nil, "unused quota never invents recovery")

        let retrySuite = suite + ".retry"
        let retryDefaults = UserDefaults(suiteName: retrySuite)!
        defer { retryDefaults.removePersistentDomain(forName: retrySuite) }
        let retryService = FakeResetNotificationService()
        let retryController = UsageNotificationController(defaults: retryDefaults, service: retryService)
        await retryController.setResetEnabled(true)
        await retryController.receive(account([before]), displayName: "개인", fetchedAt: now, now: now)
        retryService.failSend = true
        await retryController.receive(account([after]), displayName: "개인", fetchedAt: crossed, now: crossed)
        expect(retryService.sends.isEmpty, "delivery failure not marked successful")
        retryService.failSend = false
        await retryController.receive(account([after]), displayName: "개인", fetchedAt: crossed.addingTimeInterval(1), now: crossed.addingTimeInterval(1))
        expect(retryService.sends.count == 1, "failed reset send retries with fresh snapshot")
        retryService.state = .denied
        await retryController.refresh()
        expect(retryController.message.contains("차단"), "permission change replaces obsolete send feedback")
        await retryController.setResetEnabled(false)
        await retryController.setResetEnabled(true)
        expect(retryService.requests == 1 && !retryController.canTest, "denied reset toggle never repeats system permission prompt")
        retryService.state = .allowed
        await retryController.receive(account([limit(used: 5, end: 630)]), displayName: "개인", fetchedAt: now.addingTimeInterval(331), now: now.addingTimeInterval(331))
        expect(retryService.sends.count == 1, "permission restoration starts fresh baseline without backlog")
        let combinedSuite = suite + ".combined"
        let combinedDefaults = UserDefaults(suiteName: combinedSuite)!
        defer { combinedDefaults.removePersistentDomain(forName: combinedSuite) }
        let combinedService = FakeResetNotificationService()
        let combined = UsageNotificationController(defaults: combinedDefaults, service: combinedService)
        await combined.setEnabled(true)
        await combined.setResetEnabled(true)
        await combined.receive(account([limit(used: 99)]), displayName: "개인", fetchedAt: now, now: now)
        let stillLow = account([limit(used: 95, end: 330)])
        async let combinedFirst: Void = combined.receive(stillLow, displayName: "개인", fetchedAt: crossed, now: crossed)
        async let combinedSecond: Void = combined.receive(stillLow, displayName: "개인", fetchedAt: crossed, now: crossed)
        _ = await (combinedFirst, combinedSecond)
        expect(combinedService.sends.count == 2 && combinedService.sends.last!.0.hasPrefix("usagebuddy-reset-"), "simultaneous reset and low balance share one banner")
        await combined.receive(stillLow, displayName: "개인", fetchedAt: crossed.addingTimeInterval(1), now: crossed.addingTimeInterval(1))
        expect(combinedService.sends.count == 2, "combined reset notification also deduplicates low threshold on next poll")
        let initial = UsageAccount(id: ClaudeBridge.accountID, defaultName: "Claude", symbol: "star",
                                   limits: [limit(used: 75)], sessionHash: "a")
        let next = UsageAccount(id: ClaudeBridge.accountID, defaultName: "Claude", symbol: "star",
                                limits: [limit(used: 3, end: 330)], sessionHash: "b")
        await combined.receive(initial, displayName: "Claude", fetchedAt: now, now: now)
        await combined.receive(next, displayName: "Claude", fetchedAt: crossed, now: crossed)
        expect(combinedService.sends.count == 2, "no Claude reset notifications across sessions")
        print("PASS: \(count) reset notification checks (fake service; no real permissions or notifications changed)")
    }
}
