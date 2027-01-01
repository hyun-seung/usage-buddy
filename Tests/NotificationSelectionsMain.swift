import Foundation

@MainActor
final class FakeSelectionNotificationService: UsageNotificationService {
    var sends: [(String, String)] = []
    var failSend = false
    func permission() async -> UsageNotificationPermission { .allowed }
    func requestPermission() async throws { fatalError("Already authorized fixture must never prompt") }
    func send(id: String, title: String, body: String) async throws {
        await Task.yield()
        if failSend { throw CocoaError(.featureUnsupported) }
        sends.append((id, body))
    }
}

@main
struct NotificationSelectionTests {
    enum BurstFailure: Error { case missingPreferences, wrongAlertCountOrContent, childFailed }
    // Two separate processes exercise the on-disk ledgers across a real process exit.
    @MainActor
    static func burst(_ run: UUID, replay: Bool) async throws {
        let suite = "dev.usagebuddy.notification-burst." + run.uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let service = FakeSelectionNotificationService()
        let controller = UsageNotificationController(defaults: defaults, service: service)
        if !replay {
            await controller.setEnabled(true)
            await controller.setResetEnabled(true)
        }
        guard controller.enabled && controller.resetEnabled else { throw BurstFailure.missingPreferences }
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        func sample(_ baseline: Bool) -> UsageAccount {
            UsageAccount(id: "codex:burst", defaultName: "샘플", symbol: "person", limits: [
                UsageLimit(id: "short", label: "단기", usedPercent: baseline ? 60 : 10,
                           resetsAt: now.addingTimeInterval(baseline ? -10 : 290), windowDurationMins: 5),
                UsageLimit(id: "week", label: "주간", usedPercent: baseline ? 70 : 95,
                           resetsAt: now.addingTimeInterval(86400), windowDurationMins: 10080)
            ])
        }
        let before = now.addingTimeInterval(-30)
        await controller.receive(sample(true), displayName: "샘플", fetchedAt: before, now: before)
        let current = sample(false)
        let jobs = (0..<100).map { _ in
            Task { @MainActor in
                await controller.receive(current, displayName: "샘플", fetchedAt: now, now: now)
            }
        }
        for job in jobs { await job.value }
        guard service.sends.count == (replay ? 0 : 1),
              replay || (service.sends[0].1.contains("초기화") && service.sends[0].1.contains("부족")) else {
            throw BurstFailure.wrongAlertCountOrContent
        }
        defaults.synchronize()
        print("PASS: 100 concurrent mixed snapshots, replay=\(replay), sent=\(service.sends.count)")
    }

    static func checkRestart() throws {
        let run = UUID()
        let suite = "dev.usagebuddy.notification-burst." + run.uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        for phase in ["--burst", "--replay"] {
            let process = Process()
            process.executableURL = Bundle.main.executableURL!
            process.arguments = [phase, run.uuidString]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw BurstFailure.childFailed }
        }
    }

    @MainActor
    static func main() async throws {
        let args = CommandLine.arguments
        if args.count == 3, ["--burst", "--replay"].contains(args[1]), let run = UUID(uuidString: args[2]) {
            try await burst(run, replay: args[1] == "--replay")
            return
        }
        // Cross-process defaults require a writable macOS preferences domain.
        if args.count == 2 && args[1] == "--restart-check" {
            try checkRestart()
            return
        }
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let suite = "dev.usagebuddy.notification-selections.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsageStore(defaults: defaults)
        let personal = store.accounts[0], work = store.accounts[1]
        let short = personal.limits[0], weekly = personal.limits[1]
        expect(store.preferences.notificationLimitSelections.isEmpty && store.isNotificationLimitEnabled(short, for: personal.id), "legacy default watches all windows")
        _ = store.selectLimit(weekly.id, for: personal.id)
        store.setAllNotificationLimits(false, for: personal.id)
        expect(store.isNotificationLimitEnabled(short, for: personal.id) && store.isNotificationLimitEnabled(weekly, for: personal.id), "custom mode starts with currently provided windows")
        store.setNotificationLimit(short, enabled: false, for: personal.id)
        expect(!store.isNotificationLimitEnabled(short, for: personal.id) && store.isNotificationLimitEnabled(weekly, for: personal.id), "one window can be excluded")
        expect(store.preferences.limitSelections[personal.id]?.matches(weekly) == true, "notification choice does not change menu bar window")
        expect(store.preferences.notificationLimitSelections[work.id] == nil, "other account unaffected")
        let restored = UsageStore(defaults: defaults)
        expect(!restored.isNotificationLimitEnabled(short, for: personal.id) && restored.isNotificationLimitEnabled(weekly, for: personal.id), "scope survives reload")
        store.setNotificationLimit(weekly, enabled: false, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id] == [], "explicit empty selection mutes account")
        expect(UsageStore(defaults: defaults).preferences.notificationLimitSelections[personal.id] == [], "mute survives reload without widening to all")
        store.setNotificationLimit(short, enabled: true, for: personal.id)
        store.setNotificationLimit(short, enabled: true, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id]?.count == 1, "repeated enable does not duplicate selection")
        let changedDuration = UsageLimit(id: short.id, label: "changed", usedPercent: 90, resetsAt: nil, windowDurationMins: 60)
        expect(!store.isNotificationLimitEnabled(changedDuration, for: personal.id), "same id with different duration is not silently selected")
        let newWindow = UsageLimit(id: "new", label: "new", usedPercent: 90, resetsAt: nil, windowDurationMins: 15)
        expect(!store.isNotificationLimitEnabled(newWindow, for: personal.id), "new window excluded in explicit mode")
        let beforeInvalid = store.preferences
        store.setNotificationLimit(newWindow, enabled: true, for: personal.id)
        store.setAllNotificationLimits(false, for: "missing")
        expect(store.preferences == beforeInvalid, "unavailable window and unknown account edits rejected")
        store.setAllNotificationLimits(true, for: personal.id)
        expect(store.preferences.notificationLimitSelections[personal.id] == nil && store.isNotificationLimitEnabled(newWindow, for: personal.id), "all mode opts into newly provided windows")
        var object = try JSONSerialization.jsonObject(with: defaults.data(forKey: "preferences.v1")!) as! [String: Any]
        object.removeValue(forKey: "notificationLimitSelections")
        let oldPreferences = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object))
        expect(oldPreferences.notificationLimitSelections.isEmpty && oldPreferences.limitSelections[personal.id]?.matches(weekly) == true, "old preferences decode with all notifications and preserve menu selection")
        object["notificationLimitSelections"] = [personal.id: [["id": "", "windowDurationMins": -1], ["id": "short", "windowDurationMins": 300], ["id": "short", "windowDurationMins": 300]], "unknown": []]
        defaults.set(try JSONSerialization.data(withJSONObject: object), forKey: "preferences.v1")
        let sanitized = UsageStore(defaults: defaults)
        expect(sanitized.preferences.notificationLimitSelections[personal.id]?.count == 1 && sanitized.preferences.notificationLimitSelections["unknown"] == nil, "invalid and duplicate saved selectors sanitized")

        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        func limit(_ id: String, used: Double, end: TimeInterval, duration: Int = 5) -> UsageLimit {
            UsageLimit(id: id, label: id, usedPercent: used, resetsAt: now.addingTimeInterval(end), windowDurationMins: duration)
        }
        func account(_ id: String = "codex:a", used: Double = 90, end: TimeInterval = 30, duration: Int = 5) -> UsageAccount {
            UsageAccount(id: id, defaultName: "fixture@example.test", symbol: "person",
                limits: [limit("short", used: used, end: end, duration: duration), limit("weekly", used: used, end: end, duration: duration)], planType: "pro")
        }
        let weeklyOnly = [LimitSelection(id: "weekly", windowDurationMins: 5)]
        let shortOnly = [LimitSelection(id: "short", windowDurationMins: 5)]
        let service = FakeSelectionNotificationService()
        let controller = UsageNotificationController(defaults: defaults, service: service)
        await controller.setEnabled(true)
        await controller.setResetEnabled(true)
        await controller.receive(account(), displayName: "개인", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 1 && service.sends[0].1.contains("weekly"), "low notification applies explicit whitelist")
        await controller.receive(account(used: 10, end: 330), displayName: "개인", fetchedAt: now.addingTimeInterval(31), now: now.addingTimeInterval(31), allowedLimits: weeklyOnly)
        expect(service.sends.count == 2 && service.sends.last!.0.hasPrefix("usagebuddy-reset-") && service.sends.last!.1.contains("weekly"), "reset notification uses same whitelist")
        await controller.receive(account(used: 95, end: 330), displayName: "개인", fetchedAt: now.addingTimeInterval(32), now: now.addingTimeInterval(32), allowedLimits: [])
        expect(service.sends.count == 2, "empty whitelist prevents all notification types")
        await controller.receive(account(used: 1, end: 630), displayName: "개인", fetchedAt: now.addingTimeInterval(331), now: now.addingTimeInterval(331), allowedLimits: shortOnly)
        expect(service.sends.count == 2, "newly selected window starts baseline without retrospective reset")
        await controller.receive(account(used: 50, end: 630), displayName: "개인", fetchedAt: now.addingTimeInterval(332), now: now.addingTimeInterval(332), allowedLimits: shortOnly)
        await controller.receive(account(used: 1, end: 930), displayName: "개인", fetchedAt: now.addingTimeInterval(631), now: now.addingTimeInterval(631), allowedLimits: shortOnly)
        expect(service.sends.count == 3 && service.sends.last!.1.contains("short"), "new selection can notify on later confirmed reset")
        await controller.receive(account("codex:b"), displayName: "업무", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 4, "other account keeps separate low notifications")
        await controller.receive(account(used: 1, end: 930), displayName: "개인", fetchedAt: now.addingTimeInterval(632), now: now.addingTimeInterval(632), allowedLimits: [])
        await controller.receive(account("codex:b", used: 10, end: 330), displayName: "업무", fetchedAt: now.addingTimeInterval(31), now: now.addingTimeInterval(31), allowedLimits: weeklyOnly)
        expect(service.sends.count == 5 && service.sends.last!.0.hasPrefix("usagebuddy-reset-"), "changing one account scope preserves other account reset baseline")
        await controller.receive(account("codex:changed", duration: 60), displayName: "변경", fetchedAt: now, now: now, allowedLimits: weeklyOnly)
        expect(service.sends.count == 5, "changed period does not fall back to another interval")
        let both = account("codex:all")
        async let first: Void = controller.receive(both, displayName: "fixture@example.test", fetchedAt: now, now: now)
        async let second: Void = controller.receive(both, displayName: "fixture@example.test", fetchedAt: now, now: now)
        _ = await (first, second)
        expect(service.sends.count == 6, "concurrent low snapshots produce one account notification")
        let lowBody = service.sends.last!.1
        expect(lowBody.contains("short") && lowBody.contains("weekly") && !lowBody.contains("@"), "both windows without email")
        let restarted = UsageNotificationController(defaults: defaults, service: service)
        await restarted.receive(both, displayName: "전체", fetchedAt: now, now: now)
        expect(service.sends.count == 6, "both low records persist across restart")
        let recovered = account("codex:all", used: 4, end: 330)
        let next = now.addingTimeInterval(31)
        await restarted.receive(recovered, displayName: "전체", fetchedAt: next, now: next)
        expect(service.sends.count == 7 && service.sends.last!.1.contains("short") &&
               service.sends.last!.1.contains("weekly") && service.sends.last!.1.contains("96%"), "grouped recoveries use actual balance")
        await restarted.receive(recovered, displayName: "전체", fetchedAt: next, now: next)
        expect(service.sends.count == 7, "each recovery deduplicated")

        let baseline = account("codex:mixed", used: 60)
        await restarted.receive(baseline, displayName: "혼합", fetchedAt: now, now: now)
        let mixed = UsageAccount(id: baseline.id, defaultName: "혼합", symbol: "person", limits: [
            limit("short", used: 10, end: 330), limit("weekly", used: 95, end: 330)
        ], planType: "pro")
        service.failSend = true
        await restarted.receive(mixed, displayName: "혼합", fetchedAt: next, now: next)
        expect(service.sends.count == 7, "failed batch is not delivered")
        service.failSend = false
        let retry = next.addingTimeInterval(1)
        await restarted.receive(mixed, displayName: "혼합", fetchedAt: retry, now: retry)
        let mixedBody = service.sends.last!.1
        expect(service.sends.count == 8 && mixedBody.contains("short 초기화") && mixedBody.contains("90%") &&
               mixedBody.contains("weekly 부족") && mixedBody.contains("5%"), "retry includes both kinds and percentages")
        await restarted.receive(mixed, displayName: "혼합", fetchedAt: retry, now: retry)
        expect(service.sends.count == 8, "mixed notification updates both ledgers")
        let more = UsageAccount(id: "codex:more", defaultName: "추가", symbol: "star", limits: [
            limit("one", used: 80, end: 330), limit("two", used: 90, end: 330),
            limit("three", used: 100, end: 330), limit("four", used: 20, end: 330)
        ])
        await restarted.receive(more, displayName: "추가", fetchedAt: retry, now: retry)
        let summary = service.sends.last!.1
        expect(service.sends.count == 9 && summary.hasPrefix("추가 · three") && summary.contains("two") &&
               summary.contains("외 1개") && !summary.contains("one") && !summary.contains("four"), "lowest balances first, eligible overflow only")
        await restarted.receive(more, displayName: "추가", fetchedAt: retry, now: retry)
        expect(service.sends.count == 9, "summarized windows also deduplicate")
        let changed = UsageAccount(id: more.id, defaultName: "추가", symbol: "star", limits: [
            limit("one", used: 80, end: 330), limit("two", used: 90, end: 330),
            limit("three", used: 100, end: 330), limit("four", used: 99, end: 330)
        ])
        await restarted.receive(changed, displayName: "추가", fetchedAt: retry.addingTimeInterval(1), now: retry.addingTimeInterval(1))
        expect(service.sends.count == 10 && service.sends.last!.1.contains("four") && !service.sends.last!.1.contains("two"),
               "a new low in the same account still notifies independently")
        let scoped = UsageStore(defaults: defaults)
        scoped.setAllNotificationLimits(true, for: personal.id)
        scoped.setNotificationLimit(short, enabled: false, for: personal.id)
        let saved = scoped.preferences.notificationLimitSelections[personal.id]
        expect(saved == [weekly.selection], "weekly-only scope before muting")
        scoped.setAccountNotifications(false, for: personal.id)
        scoped.setAccountNotifications(false, for: "missing")
        let muted = UsageStore(defaults: defaults)
        expect(muted.preferences.mutedNotificationAccountIDs == [personal.id] &&
               muted.accountNotificationsEnabled(work.id), "account mute survives restart in isolation")
        let observer = UsageNotificationController(defaults: defaults, service: service)
        observer.observeAccountSettings(in: muted)
        let recent = account(personal.id, duration: 10080)
        let start = service.sends.count
        await observer.receive(recent, displayName: "Personal", fetchedAt: now, now: now, allowedLimits: saved)
        expect(service.sends.count == start, "muted account suppresses even a returning saved window")
        await observer.receive(account(work.id), displayName: "Work", fetchedAt: now, now: now)
        expect(service.sends.count == start + 1, "another account continues to notify")
        muted.setAccountNotifications(true, for: personal.id)
        expect(muted.preferences.notificationLimitSelections[personal.id] == saved &&
               UsageStore(defaults: defaults).accountNotificationsEnabled(personal.id), "unmute retains the user's window choices")
        await observer.receive(recent, displayName: "Personal", fetchedAt: now, now: now, allowedLimits: saved)
        expect(service.sends.count == start + 2 && service.sends.last!.1.contains("weekly") &&
               !service.sends.last!.1.contains("short"), "only the saved window alerts after unmute")
        muted.setAccountNotifications(false, for: personal.id)
        muted.setAccountNotifications(true, for: personal.id)
        await observer.receive(recent, displayName: "Personal", fetchedAt: now, now: now, allowedLimits: saved)
        expect(service.sends.count == start + 2, "mute never erases low alert deduplication")
        muted.setAccountNotifications(false, for: personal.id)
        muted.setAccountNotifications(true, for: personal.id)
        await observer.receive(account(personal.id, used: 1, end: 330, duration: 10080),
                               displayName: "Personal", fetchedAt: next, now: next, allowedLimits: saved)
        expect(service.sends.count == start + 2, "quick mute cycle prevents retrospective reset")
        await observer.receive(account(work.id, used: 1, end: 330), displayName: "Work", fetchedAt: next, now: next)
        expect(service.sends.count == start + 3, "other account keeps its reset baseline")
        print("PASS: \(count) account notification window checks (synthetic data and fake service only)")
    }
}
